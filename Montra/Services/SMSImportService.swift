import Foundation
import CryptoKit
import SwiftData

enum SMSImportOutcome: Equatable {
    case imported(String)
    case needsReview(String)
    case duplicate
    case ignored(String)

    var message: String {
        switch self {
        case .imported(let s): return s
        case .needsReview(let s): return "Needs review: \(s)"
        case .duplicate: return "Already imported."
        case .ignored(let s): return s
        }
    }
}

enum SMSImportService {
    /// Normalised hash so the same SMS can never be imported twice, even via two triggers.
    static func fingerprint(_ text: String) -> String {
        let normalized = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor
    static func process(_ text: String, store: MontraStore, now: Date = Date(), calendar: Calendar = .current) throws -> SMSImportOutcome {
        guard let parsed = BankSMSParser.parse(text, now: now, calendar: calendar) else {
            return .ignored("Not a bank transaction alert — nothing imported.")
        }
        let ctx = store.context
        let fp = fingerprint(text)
        if try ctx.fetch(FetchDescriptor<SMSImport>()).contains(where: { $0.fingerprint == fp }) { return .duplicate }

        let settings = store.settings()
        let accounts = try ctx.fetch(FetchDescriptor<Account>()).filter { !$0.isArchived }
        let account = matchAccount(parsed.accountLast4, accounts)
        let date = parsed.date ?? now
        let categories = try ctx.fetch(FetchDescriptor<Category>())
        let (catID, subID) = suggestCategory(merchant: parsed.merchant, kind: parsed.kind, categories: categories, context: ctx)

        let existing = try ctx.fetch(FetchDescriptor<Transaction>())
        let possibleDuplicate = existing.contains { t in
            t.kind == parsed.kind && t.amount == parsed.amount && abs(t.date.timeIntervalSince(date)) <= 36 * 3600
                && (account == nil || t.account?.id == account?.id)
        }

        var reason: String?
        if account == nil {
            reason = parsed.accountLast4.map { "no account is set up with last digits \($0)" } ?? "the message doesn't say which account"
        } else if possibleDuplicate {
            reason = "looks like a transaction you already have"
        } else if !settings.autoImportSMS {
            reason = "auto-import is off"
        }

        let money = Money.format(parsed.amount, currencyCode: store.currencyCode)
        let label = "\(parsed.kind == .income ? "income" : "expense") \(money)" + (parsed.merchant.isEmpty ? "" : " (\(parsed.merchant))")

        if let reason {
            let item = SMSImport(fingerprint: fp, status: .pending, rawText: text, receivedAt: now, kind: parsed.kind, amount: parsed.amount,
                                 date: date, merchant: parsed.merchant, accountHint: parsed.accountLast4 ?? "", reason: reason)
            item.suggestedAccountID = account?.id; item.suggestedCategoryID = catID; item.suggestedSubcategoryID = subID
            ctx.insert(item)
            try store.save()
            return .needsReview("\(label) — \(reason).")
        }

        guard let account else { return .ignored("No account.") }
        let tx = makeTransaction(kind: parsed.kind, amount: parsed.amount, date: date, merchant: parsed.merchant,
                                 account: account, category: categories.first { $0.id == catID },
                                 subcategory: categories.flatMap(\.subcategories).first { $0.id == subID }, context: ctx)
        let item = SMSImport(fingerprint: fp, status: .imported, rawText: "", receivedAt: now, kind: parsed.kind, amount: parsed.amount,
                             date: date, merchant: parsed.merchant, accountHint: parsed.accountLast4 ?? "", reason: "")
        item.transactionID = tx.id
        ctx.insert(item)
        try store.save()
        return .imported("Saved \(label) to \(account.name).")
    }

    @MainActor
    static func approve(_ item: SMSImport, accountID: UUID, categoryID: UUID?, subcategoryID: UUID?, store: MontraStore) throws {
        let ctx = store.context
        guard item.status == .pending else { return }
        guard let account = try ctx.fetch(FetchDescriptor<Account>()).first(where: { $0.id == accountID }) else { throw ValidationError.missingAccount }
        let categories = try ctx.fetch(FetchDescriptor<Category>())
        let category = categories.first { $0.id == categoryID }
        if let category, category.kind.transactionKind != item.kind { throw ValidationError.categoryKindMismatch }
        let sub = category?.subcategories.first { $0.id == subcategoryID }
        let tx = makeTransaction(kind: item.kind, amount: item.amount, date: item.date, merchant: item.merchant,
                                 account: account, category: category, subcategory: sub, context: ctx)
        item.status = .imported
        item.rawText = ""
        item.transactionID = tx.id
        try store.save()
    }

    @MainActor
    static func dismiss(_ item: SMSImport, store: MontraStore) throws {
        item.status = .dismissed
        item.rawText = ""
        try store.save()
    }

    @MainActor
    static func pendingCount(context: ModelContext) -> Int {
        ((try? context.fetch(FetchDescriptor<SMSImport>())) ?? []).filter { $0.status == .pending }.count
    }

    // MARK: Internals

    private static func matchAccount(_ last4: String?, _ accounts: [Account]) -> Account? {
        guard let last4, !last4.isEmpty else { return nil }
        let hits = accounts.filter { !$0.last4.isEmpty && (last4.hasSuffix($0.last4) || $0.last4.hasSuffix(last4)) }
        return hits.count == 1 ? hits[0] : nil
    }

    /// Prefers what the user previously chose for the same payee; falls back to keyword matching.
    @MainActor
    private static func suggestCategory(merchant: String, kind: TransactionKind, categories: [Category], context: ModelContext) -> (UUID?, UUID?) {
        guard !merchant.isEmpty else { return (nil, nil) }
        let past = ((try? context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? [])
            .first { $0.kind == kind && $0.category != nil && $0.payee.caseInsensitiveCompare(merchant) == .orderedSame }
        if let past { return (past.category?.id, past.subcategory?.id) }
        let refs = categories.map { c in CategoryRef(id: c.id, name: c.name, kind: c.kind, subcategories: c.subcategories.map { NamedRef(id: $0.id, name: $0.name) }) }
        let r = NaturalLanguageParser.suggestCategory(for: merchant, kind: kind, categories: refs)
        return (r.category, r.subcategory)
    }

    @MainActor
    private static func makeTransaction(kind: TransactionKind, amount: Decimal, date: Date, merchant: String, account: Account,
                                        category: Category?, subcategory: Subcategory?, context: ModelContext) -> Transaction {
        let t = Transaction(kind: kind, amount: amount, date: date, note: "SMS import", payee: merchant)
        context.insert(t)
        t.account = account
        t.category = category
        t.subcategory = (subcategory != nil && subcategory?.category?.id == category?.id) ? subcategory : nil
        return t
    }
}

/// Messages received while the phone is locked can't open the (file-protected) database.
/// They are parked in a file that iOS lets us create while locked and read only after unlock.
enum SMSOutbox {
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Montra/Outbox", directoryHint: .isDirectory)
    }
    private struct Item: Codable { let text: String; let receivedAt: Date }

    static func enqueue(_ text: String, now: Date = Date(), directory: URL = defaultDirectory) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Item(text: text, receivedAt: now))
        try data.write(to: directory.appending(path: "\(UUID().uuidString).sms"), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    static func pendingFiles(directory: URL = defaultDirectory) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "sms" }
    }

    /// Imports every parked message; each file is deleted once handled. Returns how many were handled.
    @MainActor
    @discardableResult
    static func drain(store: MontraStore, directory: URL = defaultDirectory) -> Int {
        var handled = 0
        for url in pendingFiles(directory: directory).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: url), let item = try? JSONDecoder().decode(Item.self, from: data) else { continue }
            do {
                _ = try SMSImportService.process(item.text, store: store, now: item.receivedAt)
                try? FileManager.default.removeItem(at: url)
                handled += 1
            } catch { continue }
        }
        return handled
    }
}

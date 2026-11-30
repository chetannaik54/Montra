import Foundation
import CryptoKit
import CommonCrypto
import SwiftData

// MARK: - DTOs (amounts are strings: lossless Decimal round-trip)

struct BackupPayload: Codable {
    static let currentFormat = 1
    var formatVersion: Int
    var createdAt: Date
    var appVersion: String
    var currencyCode: String
    var accounts: [AccountDTO]
    var categories: [CategoryDTO]
    var transactions: [TransactionDTO]
    var budgets: [BudgetDTO]
}

struct AccountDTO: Codable {
    var id: UUID; var name: String; var typeRaw: String; var openingBalance: String
    var currencyCode: String; var colorHex: String; var iconName: String
    var isArchived: Bool; var includeInNetWorth: Bool; var sortOrder: Int; var createdAt: Date
}
struct SubcategoryDTO: Codable { var id: UUID; var name: String; var sortOrder: Int }
struct CategoryDTO: Codable {
    var id: UUID; var name: String; var kindRaw: String; var iconName: String
    var colorHex: String; var sortOrder: Int; var subcategories: [SubcategoryDTO]
}
struct TransactionDTO: Codable {
    var id: UUID; var kindRaw: String; var amount: String; var date: Date
    var note: String; var payee: String; var createdAt: Date; var updatedAt: Date
    var accountID: UUID?; var destinationAccountID: UUID?
    var categoryID: UUID?; var subcategoryID: UUID?
}
struct BudgetDTO: Codable {
    var id: UUID; var amount: String; var periodRaw: String; var startDate: Date
    var warningThreshold: String; var isActive: Bool; var categoryID: UUID?
}

enum BackupError: LocalizedError, Equatable {
    case passphraseTooShort, wrongPassphraseOrCorrupt, notABackup, unsupportedVersion(Int), invalidData(String)
    var errorDescription: String? {
        switch self {
        case .passphraseTooShort: return "Use a passphrase of at least 8 characters."
        case .wrongPassphraseOrCorrupt: return "Wrong passphrase, or the backup file is damaged."
        case .notABackup: return "This file is not a Montra backup."
        case .unsupportedVersion(let v): return "This backup (format \(v)) was made by a newer version of Montra."
        case .invalidData(let why): return "Backup data is inconsistent: \(why)"
        }
    }
}

/// Encrypted local backup: MAGIC(4) | version(1) | salt(16) | AES-GCM(combined).
/// Key = PBKDF2-HMAC-SHA256(passphrase, salt, 200k rounds).
enum BackupService {
    private static let magic = Data("MNTR".utf8)
    private static let containerVersion: UInt8 = 1
    private static let saltLength = 16
    static var rounds: UInt32 = 200_000   // lowered in tests

    // MARK: Export

    @MainActor
    static func makePayload(context: ModelContext, currencyCode: String) throws -> BackupPayload {
        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]))
        let categories = try context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))
        let transactions = try context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date)]))
        let budgets = try context.fetch(FetchDescriptor<Budget>(sortBy: [SortDescriptor(\.createdAt)]))
        return BackupPayload(
            formatVersion: BackupPayload.currentFormat,
            createdAt: Date(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            currencyCode: currencyCode,
            accounts: accounts.map {
                AccountDTO(id: $0.id, name: $0.name, typeRaw: $0.typeRaw, openingBalance: Money.canonicalString($0.openingBalance),
                           currencyCode: $0.currencyCode, colorHex: $0.colorHex, iconName: $0.iconName,
                           isArchived: $0.isArchived, includeInNetWorth: $0.includeInNetWorth,
                           sortOrder: $0.sortOrder, createdAt: $0.createdAt)
            },
            categories: categories.map { c in
                CategoryDTO(id: c.id, name: c.name, kindRaw: c.kindRaw, iconName: c.iconName, colorHex: c.colorHex,
                            sortOrder: c.sortOrder,
                            subcategories: c.subcategories.sorted { $0.sortOrder < $1.sortOrder }
                                .map { SubcategoryDTO(id: $0.id, name: $0.name, sortOrder: $0.sortOrder) })
            },
            transactions: transactions.map {
                TransactionDTO(id: $0.id, kindRaw: $0.kindRaw, amount: Money.canonicalString($0.amount), date: $0.date,
                               note: $0.note, payee: $0.payee, createdAt: $0.createdAt, updatedAt: $0.updatedAt,
                               accountID: $0.account?.id, destinationAccountID: $0.destinationAccount?.id,
                               categoryID: $0.category?.id, subcategoryID: $0.subcategory?.id)
            },
            budgets: budgets.map {
                BudgetDTO(id: $0.id, amount: Money.canonicalString($0.amount), periodRaw: $0.periodRaw,
                          startDate: $0.startDate, warningThreshold: Money.canonicalString($0.warningThreshold),
                          isActive: $0.isActive, categoryID: $0.category?.id)
            })
    }

    @MainActor
    static func export(context: ModelContext, currencyCode: String, passphrase: String) throws -> Data {
        try encrypt(makePayload(context: context, currencyCode: currencyCode), passphrase: passphrase)
    }

    static func encrypt(_ payload: BackupPayload, passphrase: String) throws -> Data {
        guard passphrase.count >= 8 else { throw BackupError.passphraseTooShort }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(payload)
        let salt = Data((0..<saltLength).map { _ in UInt8.random(in: 0...255) })
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let sealed = try AES.GCM.seal(json, using: key)
        guard let combined = sealed.combined else { throw BackupError.wrongPassphraseOrCorrupt }
        return magic + Data([containerVersion]) + salt + combined
    }

    // MARK: Restore

    static func decrypt(_ data: Data, passphrase: String) throws -> BackupPayload {
        let header = magic.count + 1 + saltLength
        guard data.count > header + 28, data.prefix(magic.count) == magic else { throw BackupError.notABackup }
        guard data[magic.count] == containerVersion else { throw BackupError.unsupportedVersion(Int(data[magic.count])) }
        let salt = data.subdata(in: (magic.count + 1)..<header)
        let combined = data.subdata(in: header..<data.count)
        let json: Data
        do {
            let key = try deriveKey(passphrase: passphrase, salt: salt)
            json = try AES.GCM.open(AES.GCM.SealedBox(combined: combined), using: key)
        } catch {
            throw BackupError.wrongPassphraseOrCorrupt
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(BackupPayload.self, from: json) else { throw BackupError.wrongPassphraseOrCorrupt }
        guard payload.formatVersion <= BackupPayload.currentFormat else { throw BackupError.unsupportedVersion(payload.formatVersion) }
        return payload
    }

    /// Validates fully BEFORE touching the database; then replaces all data atomically
    /// (rolls back on any failure).
    @MainActor
    static func restore(_ data: Data, passphrase: String, context: ModelContext) throws {
        let payload = try decrypt(data, passphrase: passphrase)
        try validate(payload)

        do {
            try context.delete(model: Transaction.self)
            try context.delete(model: Budget.self)
            try context.delete(model: Subcategory.self)
            try context.delete(model: Category.self)
            try context.delete(model: Account.self)

            var accounts: [UUID: Account] = [:]
            for dto in payload.accounts {
                let a = Account(id: dto.id, name: dto.name, type: AccountType(rawValue: dto.typeRaw) ?? .other,
                                openingBalance: Money.fromCanonical(dto.openingBalance) ?? 0,
                                currencyCode: dto.currencyCode, colorHex: dto.colorHex, iconName: dto.iconName,
                                includeInNetWorth: dto.includeInNetWorth, sortOrder: dto.sortOrder)
                a.isArchived = dto.isArchived
                a.createdAt = dto.createdAt
                context.insert(a)
                accounts[dto.id] = a
            }
            var categories: [UUID: Category] = [:]
            var subcategories: [UUID: Subcategory] = [:]
            for dto in payload.categories {
                let c = Category(id: dto.id, name: dto.name, kind: CategoryKind(rawValue: dto.kindRaw) ?? .expense,
                                 iconName: dto.iconName, colorHex: dto.colorHex, sortOrder: dto.sortOrder)
                context.insert(c)
                categories[dto.id] = c
                for sdto in dto.subcategories {
                    let s = Subcategory(id: sdto.id, name: sdto.name, sortOrder: sdto.sortOrder)
                    context.insert(s)
                    s.category = c
                    subcategories[sdto.id] = s
                }
            }
            for dto in payload.transactions {
                let t = Transaction(id: dto.id, kind: TransactionKind(rawValue: dto.kindRaw) ?? .expense,
                                    amount: Money.fromCanonical(dto.amount) ?? 0, date: dto.date,
                                    note: dto.note, payee: dto.payee)
                t.createdAt = dto.createdAt
                t.updatedAt = dto.updatedAt
                context.insert(t)
                t.account = dto.accountID.flatMap { accounts[$0] }
                t.destinationAccount = dto.destinationAccountID.flatMap { accounts[$0] }
                t.category = dto.categoryID.flatMap { categories[$0] }
                t.subcategory = dto.subcategoryID.flatMap { subcategories[$0] }
            }
            for dto in payload.budgets {
                let b = Budget(id: dto.id, amount: Money.fromCanonical(dto.amount) ?? 0,
                               period: BudgetPeriod(rawValue: dto.periodRaw) ?? .monthly,
                               startDate: dto.startDate,
                               warningThreshold: Money.fromCanonical(dto.warningThreshold) ?? Decimal(string: "0.8")!)
                b.isActive = dto.isActive
                context.insert(b)
                b.category = dto.categoryID.flatMap { categories[$0] }
            }
            if let settings = try context.fetch(FetchDescriptor<FinancialSettings>()).first {
                settings.currencyCode = payload.currencyCode
                settings.defaultsSeeded = true
                settings.hasCompletedOnboarding = true
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    static func validate(_ p: BackupPayload) throws {
        func unique(_ ids: [UUID], _ what: String) throws {
            guard Set(ids).count == ids.count else { throw BackupError.invalidData("duplicate \(what) ids") }
        }
        try unique(p.accounts.map(\.id), "account")
        try unique(p.categories.map(\.id), "category")
        try unique(p.categories.flatMap { $0.subcategories.map(\.id) }, "subcategory")
        try unique(p.transactions.map(\.id), "transaction")
        try unique(p.budgets.map(\.id), "budget")

        let accountIDs = Set(p.accounts.map(\.id))
        let categoryIDs = Set(p.categories.map(\.id))
        var subToCategory: [UUID: UUID] = [:]
        for c in p.categories { for s in c.subcategories { subToCategory[s.id] = c.id } }

        for a in p.accounts where Money.fromCanonical(a.openingBalance) == nil {
            throw BackupError.invalidData("account \(a.name) has an invalid balance")
        }
        for t in p.transactions {
            guard let amount = Money.fromCanonical(t.amount), amount > 0 else { throw BackupError.invalidData("a transaction has an invalid amount") }
            guard let kind = TransactionKind(rawValue: t.kindRaw) else { throw BackupError.invalidData("unknown transaction type") }
            guard let acc = t.accountID, accountIDs.contains(acc) else { throw BackupError.invalidData("a transaction references a missing account") }
            if kind == .transfer {
                guard let dest = t.destinationAccountID, accountIDs.contains(dest), dest != acc else {
                    throw BackupError.invalidData("a transfer has an invalid destination")
                }
            }
            if let c = t.categoryID, !categoryIDs.contains(c) { throw BackupError.invalidData("a transaction references a missing category") }
            if let s = t.subcategoryID, subToCategory[s] == nil || subToCategory[s] != t.categoryID {
                throw BackupError.invalidData("a transaction has a mismatched subcategory")
            }
        }
        for b in p.budgets {
            guard let amount = Money.fromCanonical(b.amount), amount > 0 else { throw BackupError.invalidData("a budget has an invalid amount") }
            if let c = b.categoryID, !categoryIDs.contains(c) { throw BackupError.invalidData("a budget references a missing category") }
        }
    }

    // MARK: Key derivation

    static func deriveKey(passphrase: String, salt: Data) throws -> SymmetricKey {
        let keyLength = 32
        var derived = [UInt8](repeating: 0, count: keyLength)
        let pass = Array(passphrase.utf8)
        guard !pass.isEmpty else { throw BackupError.wrongPassphraseOrCorrupt }
        let status = salt.withUnsafeBytes { saltBuf -> Int32 in
            pass.withUnsafeBufferPointer { passBuf -> Int32 in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    UnsafeRawPointer(passBuf.baseAddress!).assumingMemoryBound(to: Int8.self), pass.count,
                    saltBuf.bindMemory(to: UInt8.self).baseAddress!, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                    &derived, keyLength)
            }
        }
        guard status == Int32(kCCSuccess) else { throw BackupError.wrongPassphraseOrCorrupt }
        return SymmetricKey(data: derived)
    }
}

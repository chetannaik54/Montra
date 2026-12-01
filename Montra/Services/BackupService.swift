import Foundation
import CryptoKit
import CommonCrypto
import SwiftData

// MARK: - DTOs (amounts are strings: lossless Decimal round-trip)

struct BackupPayload: Codable {
    static let currentFormat = 2   // 2 adds Phase 2 entities (all optional, so v1 files still restore)
    var formatVersion: Int
    var createdAt: Date
    var appVersion: String
    var currencyCode: String
    var accounts: [AccountDTO]
    var categories: [CategoryDTO]
    var transactions: [TransactionDTO]
    var budgets: [BudgetDTO]
    // Format 2
    var recurring: [RecurringDTO]? = nil
    var subscriptions: [SubscriptionDTO]? = nil
    var loans: [LoanDTO]? = nil
    var creditCards: [CreditCardDTO]? = nil
    var savingsGoals: [SavingsGoalDTO]? = nil
    var assets: [AssetDTO]? = nil
    var liabilities: [LiabilityDTO]? = nil
    var smsImports: [SMSImportDTO]? = nil
}

struct RecurringDTO: Codable {
    var id: UUID; var title: String; var kindRaw: String; var amount: String; var frequencyRaw: String
    var startDate: Date; var endDate: Date?; var nextDueDate: Date; var isActive: Bool
    var accountID: UUID?; var categoryID: UUID?
}
struct SubscriptionDTO: Codable {
    var id: UUID; var name: String; var amount: String; var billingCycleRaw: String
    var nextBillingDate: Date; var reminderDaysBefore: Int; var isActive: Bool
    var accountID: UUID?; var categoryID: UUID?
}
struct EMIDTO: Codable {
    var id: UUID; var installmentNumber: Int; var dueDate: Date; var amount: String
    var principalComponent: String; var interestComponent: String; var isPaid: Bool
    var paidDate: Date?; var paymentTransactionID: UUID?
}
struct LoanDTO: Codable {
    var id: UUID; var name: String; var lender: String; var principal: String; var annualInterestRate: String
    var tenureMonths: Int; var startDate: Date; var isClosed: Bool; var accountID: UUID?; var emis: [EMIDTO]
}
struct CreditCardDTO: Codable {
    var id: UUID; var name: String; var creditLimit: String; var statementDay: Int; var dueDay: Int
    var annualInterestRate: String; var accountID: UUID?
}
struct SavingsGoalDTO: Codable {
    var id: UUID; var name: String; var targetAmount: String; var savedAmount: String; var targetDate: Date?
    var iconName: String; var colorHex: String; var isCompleted: Bool; var accountID: UUID?
}
struct AssetDTO: Codable {
    var id: UUID; var name: String; var typeRaw: String; var currentValue: String; var purchaseValue: String
    var purchaseDate: Date?; var notes: String; var updatedAt: Date
}
struct LiabilityDTO: Codable {
    var id: UUID; var name: String; var typeRaw: String; var outstandingAmount: String
    var annualInterestRate: String; var notes: String
}

struct AccountDTO: Codable {
    var id: UUID; var name: String; var typeRaw: String; var openingBalance: String
    var currencyCode: String; var colorHex: String; var iconName: String
    var isArchived: Bool; var includeInNetWorth: Bool; var sortOrder: Int; var createdAt: Date
    var last4: String? = nil
}

struct SMSImportDTO: Codable {
    var id: UUID; var fingerprint: String; var statusRaw: String; var rawText: String; var receivedAt: Date
    var kindRaw: String; var amount: String; var date: Date; var merchant: String; var accountHint: String; var reason: String
    var suggestedAccountID: UUID?; var suggestedCategoryID: UUID?; var suggestedSubcategoryID: UUID?; var transactionID: UUID?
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
    var recurringID: UUID? = nil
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
        var payload = BackupPayload(
            formatVersion: BackupPayload.currentFormat,
            createdAt: Date(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            currencyCode: currencyCode,
            accounts: accounts.map {
                AccountDTO(id: $0.id, name: $0.name, typeRaw: $0.typeRaw, openingBalance: Money.canonicalString($0.openingBalance),
                           currencyCode: $0.currencyCode, colorHex: $0.colorHex, iconName: $0.iconName,
                           isArchived: $0.isArchived, includeInNetWorth: $0.includeInNetWorth,
                           sortOrder: $0.sortOrder, createdAt: $0.createdAt, last4: $0.last4)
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
        for (dto, t) in zip(payload.transactions.indices, transactions) { payload.transactions[dto].recurringID = t.recurringSource?.id }
        payload.recurring = try context.fetch(FetchDescriptor<RecurringTransaction>()).map {
            RecurringDTO(id: $0.id, title: $0.title, kindRaw: $0.kindRaw, amount: Money.canonicalString($0.amount),
                         frequencyRaw: $0.frequencyRaw, startDate: $0.startDate, endDate: $0.endDate,
                         nextDueDate: $0.nextDueDate, isActive: $0.isActive,
                         accountID: $0.account?.id, categoryID: $0.category?.id)
        }
        payload.subscriptions = try context.fetch(FetchDescriptor<Subscription>()).map {
            SubscriptionDTO(id: $0.id, name: $0.name, amount: Money.canonicalString($0.amount), billingCycleRaw: $0.billingCycleRaw,
                            nextBillingDate: $0.nextBillingDate, reminderDaysBefore: $0.reminderDaysBefore,
                            isActive: $0.isActive, accountID: $0.account?.id, categoryID: $0.category?.id)
        }
        payload.loans = try context.fetch(FetchDescriptor<Loan>()).map { l in
            LoanDTO(id: l.id, name: l.name, lender: l.lender, principal: Money.canonicalString(l.principal),
                    annualInterestRate: Money.canonicalString(l.annualInterestRate), tenureMonths: l.tenureMonths,
                    startDate: l.startDate, isClosed: l.isClosed, accountID: l.account?.id,
                    emis: l.emis.sorted { $0.installmentNumber < $1.installmentNumber }.map {
                        EMIDTO(id: $0.id, installmentNumber: $0.installmentNumber, dueDate: $0.dueDate,
                               amount: Money.canonicalString($0.amount),
                               principalComponent: Money.canonicalString($0.principalComponent),
                               interestComponent: Money.canonicalString($0.interestComponent),
                               isPaid: $0.isPaid, paidDate: $0.paidDate, paymentTransactionID: $0.paymentTransactionID)
                    })
        }
        payload.creditCards = try context.fetch(FetchDescriptor<CreditCard>()).map {
            CreditCardDTO(id: $0.id, name: $0.name, creditLimit: Money.canonicalString($0.creditLimit),
                          statementDay: $0.statementDay, dueDay: $0.dueDay,
                          annualInterestRate: Money.canonicalString($0.annualInterestRate), accountID: $0.account?.id)
        }
        payload.savingsGoals = try context.fetch(FetchDescriptor<SavingsGoal>()).map {
            SavingsGoalDTO(id: $0.id, name: $0.name, targetAmount: Money.canonicalString($0.targetAmount),
                           savedAmount: Money.canonicalString($0.savedAmount), targetDate: $0.targetDate,
                           iconName: $0.iconName, colorHex: $0.colorHex, isCompleted: $0.isCompleted, accountID: $0.account?.id)
        }
        payload.assets = try context.fetch(FetchDescriptor<Asset>()).map {
            AssetDTO(id: $0.id, name: $0.name, typeRaw: $0.typeRaw, currentValue: Money.canonicalString($0.currentValue),
                     purchaseValue: Money.canonicalString($0.purchaseValue), purchaseDate: $0.purchaseDate,
                     notes: $0.notes, updatedAt: $0.updatedAt)
        }
        payload.liabilities = try context.fetch(FetchDescriptor<Liability>()).map {
            LiabilityDTO(id: $0.id, name: $0.name, typeRaw: $0.typeRaw, outstandingAmount: Money.canonicalString($0.outstandingAmount),
                         annualInterestRate: Money.canonicalString($0.annualInterestRate), notes: $0.notes)
        }
        payload.smsImports = try context.fetch(FetchDescriptor<SMSImport>()).map {
            SMSImportDTO(id: $0.id, fingerprint: $0.fingerprint, statusRaw: $0.statusRaw, rawText: $0.rawText, receivedAt: $0.receivedAt,
                         kindRaw: $0.kindRaw, amount: Money.canonicalString($0.amount), date: $0.date, merchant: $0.merchant,
                         accountHint: $0.accountHint, reason: $0.reason, suggestedAccountID: $0.suggestedAccountID,
                         suggestedCategoryID: $0.suggestedCategoryID, suggestedSubcategoryID: $0.suggestedSubcategoryID,
                         transactionID: $0.transactionID)
        }
        return payload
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
            try context.deleteAll(Transaction.self)
            try context.deleteAll(EMI.self)
            try context.deleteAll(Loan.self)
            try context.deleteAll(CreditCard.self)
            try context.deleteAll(RecurringTransaction.self)
            try context.deleteAll(Subscription.self)
            try context.deleteAll(SavingsGoal.self)
            try context.deleteAll(Asset.self)
            try context.deleteAll(Liability.self)
            try context.deleteAll(SMSImport.self)
            try context.deleteAll(Budget.self)
            try context.deleteAll(Subcategory.self)
            try context.deleteAll(Category.self)
            try context.deleteAll(Account.self)

            var accounts: [UUID: Account] = [:]
            for dto in payload.accounts {
                let a = Account(id: dto.id, name: dto.name, type: AccountType(rawValue: dto.typeRaw) ?? .other,
                                openingBalance: Money.fromCanonical(dto.openingBalance) ?? 0,
                                currencyCode: dto.currencyCode, colorHex: dto.colorHex, iconName: dto.iconName,
                                includeInNetWorth: dto.includeInNetWorth, sortOrder: dto.sortOrder)
                a.isArchived = dto.isArchived
                a.last4 = dto.last4 ?? ""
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
            var recurringByID: [UUID: RecurringTransaction] = [:]
            for dto in payload.recurring ?? [] {
                let r = RecurringTransaction(id: dto.id, title: dto.title, kind: TransactionKind(rawValue: dto.kindRaw) ?? .expense,
                                             amount: Money.fromCanonical(dto.amount) ?? 0, frequencyRaw: dto.frequencyRaw,
                                             startDate: dto.startDate)
                r.endDate = dto.endDate; r.nextDueDate = dto.nextDueDate; r.isActive = dto.isActive
                context.insert(r)
                r.account = dto.accountID.flatMap { accounts[$0] }
                r.category = dto.categoryID.flatMap { categories[$0] }
                recurringByID[dto.id] = r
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
                t.recurringSource = dto.recurringID.flatMap { recurringByID[$0] }
            }
            for dto in payload.subscriptions ?? [] {
                let sub = Subscription(id: dto.id, name: dto.name, amount: Money.fromCanonical(dto.amount) ?? 0,
                                       billingCycleRaw: dto.billingCycleRaw, nextBillingDate: dto.nextBillingDate,
                                       reminderDaysBefore: dto.reminderDaysBefore)
                sub.isActive = dto.isActive
                context.insert(sub)
                sub.account = dto.accountID.flatMap { accounts[$0] }
                sub.category = dto.categoryID.flatMap { categories[$0] }
            }
            for dto in payload.loans ?? [] {
                let l = Loan(id: dto.id, name: dto.name, lender: dto.lender, principal: Money.fromCanonical(dto.principal) ?? 0,
                             annualInterestRate: Money.fromCanonical(dto.annualInterestRate) ?? 0,
                             tenureMonths: dto.tenureMonths, startDate: dto.startDate)
                l.isClosed = dto.isClosed
                context.insert(l)
                l.account = dto.accountID.flatMap { accounts[$0] }
                for e in dto.emis {
                    let emi = EMI(id: e.id, installmentNumber: e.installmentNumber, dueDate: e.dueDate,
                                  amount: Money.fromCanonical(e.amount) ?? 0,
                                  principalComponent: Money.fromCanonical(e.principalComponent) ?? 0,
                                  interestComponent: Money.fromCanonical(e.interestComponent) ?? 0)
                    emi.isPaid = e.isPaid; emi.paidDate = e.paidDate; emi.paymentTransactionID = e.paymentTransactionID
                    context.insert(emi)
                    emi.loan = l
                }
            }
            for dto in payload.creditCards ?? [] {
                let c = CreditCard(id: dto.id, name: dto.name, creditLimit: Money.fromCanonical(dto.creditLimit) ?? 0,
                                   statementDay: dto.statementDay, dueDay: dto.dueDay,
                                   annualInterestRate: Money.fromCanonical(dto.annualInterestRate) ?? 0)
                context.insert(c)
                c.account = dto.accountID.flatMap { accounts[$0] }
            }
            for dto in payload.savingsGoals ?? [] {
                let g = SavingsGoal(id: dto.id, name: dto.name, targetAmount: Money.fromCanonical(dto.targetAmount) ?? 0,
                                    savedAmount: Money.fromCanonical(dto.savedAmount) ?? 0, targetDate: dto.targetDate,
                                    iconName: dto.iconName, colorHex: dto.colorHex)
                g.isCompleted = dto.isCompleted
                context.insert(g)
                g.account = dto.accountID.flatMap { accounts[$0] }
            }
            for dto in payload.assets ?? [] {
                let a = Asset(id: dto.id, name: dto.name, typeRaw: dto.typeRaw, currentValue: Money.fromCanonical(dto.currentValue) ?? 0,
                              purchaseValue: Money.fromCanonical(dto.purchaseValue) ?? 0, notes: dto.notes)
                a.purchaseDate = dto.purchaseDate; a.updatedAt = dto.updatedAt
                context.insert(a)
            }
            for dto in payload.smsImports ?? [] {
                let i = SMSImport(id: dto.id, fingerprint: dto.fingerprint, status: SMSImport.Status(rawValue: dto.statusRaw) ?? .dismissed,
                                  rawText: dto.rawText, receivedAt: dto.receivedAt, kind: TransactionKind(rawValue: dto.kindRaw) ?? .expense,
                                  amount: Money.fromCanonical(dto.amount) ?? 0, date: dto.date, merchant: dto.merchant,
                                  accountHint: dto.accountHint, reason: dto.reason)
                i.suggestedAccountID = dto.suggestedAccountID; i.suggestedCategoryID = dto.suggestedCategoryID
                i.suggestedSubcategoryID = dto.suggestedSubcategoryID; i.transactionID = dto.transactionID
                context.insert(i)
            }
            for dto in payload.liabilities ?? [] {
                context.insert(Liability(id: dto.id, name: dto.name, typeRaw: dto.typeRaw,
                                         outstandingAmount: Money.fromCanonical(dto.outstandingAmount) ?? 0,
                                         annualInterestRate: Money.fromCanonical(dto.annualInterestRate) ?? 0, notes: dto.notes))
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
        try unique((p.smsImports ?? []).map(\.id), "sms import")
        guard Set((p.smsImports ?? []).map(\.fingerprint)).count == (p.smsImports ?? []).count else { throw BackupError.invalidData("duplicate sms fingerprints") }
        for i in p.smsImports ?? [] where Money.fromCanonical(i.amount) == nil || SMSImport.Status(rawValue: i.statusRaw) == nil {
            throw BackupError.invalidData("an SMS import record is invalid")
        }
        let recurringIDs = Set((p.recurring ?? []).map(\.id))
        try unique(Array(recurringIDs), "recurring")
        for r in p.recurring ?? [] {
            guard let a = Money.fromCanonical(r.amount), a > 0, Frequency(rawValue: r.frequencyRaw) != nil else { throw BackupError.invalidData("a recurring item is invalid") }
            if let acc = r.accountID, !accountIDs.contains(acc) { throw BackupError.invalidData("a recurring item references a missing account") }
            if let c = r.categoryID, !categoryIDs.contains(c) { throw BackupError.invalidData("a recurring item references a missing category") }
        }
        for t in p.transactions { if let r = t.recurringID, !recurringIDs.contains(r) { throw BackupError.invalidData("a transaction references a missing recurring item") } }
        for s in p.subscriptions ?? [] {
            guard let a = Money.fromCanonical(s.amount), a > 0 else { throw BackupError.invalidData("a subscription has an invalid amount") }
            if let acc = s.accountID, !accountIDs.contains(acc) { throw BackupError.invalidData("a subscription references a missing account") }
        }
        for l in p.loans ?? [] {
            guard let pr = Money.fromCanonical(l.principal), pr > 0, l.tenureMonths > 0, Money.fromCanonical(l.annualInterestRate) != nil else {
                throw BackupError.invalidData("a loan is invalid")
            }
            for e in l.emis where Money.fromCanonical(e.amount) == nil || Money.fromCanonical(e.principalComponent) == nil || Money.fromCanonical(e.interestComponent) == nil {
                throw BackupError.invalidData("an EMI has an invalid amount")
            }
        }
        for c in p.creditCards ?? [] {
            guard Money.fromCanonical(c.creditLimit) != nil, (1...31).contains(c.statementDay), (1...31).contains(c.dueDay) else { throw BackupError.invalidData("a credit card is invalid") }
        }
        for g in p.savingsGoals ?? [] where Money.fromCanonical(g.targetAmount) == nil || Money.fromCanonical(g.savedAmount) == nil {
            throw BackupError.invalidData("a savings goal is invalid")
        }
        for a in p.assets ?? [] where Money.fromCanonical(a.currentValue) == nil || Money.fromCanonical(a.purchaseValue) == nil {
            throw BackupError.invalidData("an asset is invalid")
        }
        for l in p.liabilities ?? [] where Money.fromCanonical(l.outstandingAmount) == nil {
            throw BackupError.invalidData("a liability is invalid")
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

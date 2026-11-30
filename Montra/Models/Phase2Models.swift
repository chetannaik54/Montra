import Foundation
import SwiftData

// Phase 2 entities. The schema is defined now so the on-disk store never needs
// a destructive change; their UI/logic arrives in Phase 2.

@Model
final class RecurringTransaction {
    @Attribute(.unique) var id: UUID
    var title: String
    var kindRaw: String
    var amount: Decimal
    var frequencyRaw: String          // daily / weekly / monthly / yearly
    var startDate: Date
    var endDate: Date?
    var nextDueDate: Date
    var isActive: Bool
    var account: Account?
    var category: Category?
    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }
    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }
    @Relationship(deleteRule: .nullify, inverse: \Transaction.recurringSource)
    var generatedTransactions: [Transaction] = []

    init(id: UUID = UUID(), title: String, kind: TransactionKind, amount: Decimal,
         frequencyRaw: String = "monthly", startDate: Date = Date()) {
        self.id = id; self.title = title; self.kindRaw = kind.rawValue; self.amount = amount
        self.frequencyRaw = frequencyRaw; self.startDate = startDate
        self.nextDueDate = startDate; self.isActive = true
    }
}

@Model
final class Subscription {
    @Attribute(.unique) var id: UUID
    var name: String
    var amount: Decimal
    var billingCycleRaw: String
    var nextBillingDate: Date
    var reminderDaysBefore: Int
    var isActive: Bool
    var account: Account?
    var category: Category?
    var billingCycle: Frequency {
        get { Frequency(rawValue: billingCycleRaw) ?? .monthly }
        set { billingCycleRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), name: String, amount: Decimal, billingCycleRaw: String = "monthly",
         nextBillingDate: Date = Date(), reminderDaysBefore: Int = 2) {
        self.id = id; self.name = name; self.amount = amount; self.billingCycleRaw = billingCycleRaw
        self.nextBillingDate = nextBillingDate; self.reminderDaysBefore = reminderDaysBefore
        self.isActive = true
    }
}

@Model
final class Loan {
    @Attribute(.unique) var id: UUID
    var name: String
    var lender: String
    var principal: Decimal
    var annualInterestRate: Decimal   // percent, e.g. 8.5
    var tenureMonths: Int
    var startDate: Date
    var isClosed: Bool
    var account: Account?
    @Relationship(deleteRule: .cascade, inverse: \EMI.loan)
    var emis: [EMI] = []

    init(id: UUID = UUID(), name: String, lender: String = "", principal: Decimal,
         annualInterestRate: Decimal, tenureMonths: Int, startDate: Date = Date()) {
        self.id = id; self.name = name; self.lender = lender; self.principal = principal
        self.annualInterestRate = annualInterestRate; self.tenureMonths = tenureMonths
        self.startDate = startDate; self.isClosed = false
    }
}

@Model
final class EMI {
    @Attribute(.unique) var id: UUID
    var installmentNumber: Int
    var dueDate: Date
    var amount: Decimal
    var principalComponent: Decimal
    var interestComponent: Decimal
    var isPaid: Bool
    var paidDate: Date?
    /// Transaction created when this EMI was marked paid (so it can be undone).
    var paymentTransactionID: UUID?
    var loan: Loan?
    var creditCard: CreditCard?

    init(id: UUID = UUID(), installmentNumber: Int, dueDate: Date, amount: Decimal,
         principalComponent: Decimal, interestComponent: Decimal) {
        self.id = id; self.installmentNumber = installmentNumber; self.dueDate = dueDate
        self.amount = amount; self.principalComponent = principalComponent
        self.interestComponent = interestComponent; self.isPaid = false
    }
}

@Model
final class CreditCard {
    @Attribute(.unique) var id: UUID
    var name: String
    var creditLimit: Decimal
    var statementDay: Int
    var dueDay: Int
    var annualInterestRate: Decimal
    var account: Account?
    @Relationship(deleteRule: .cascade, inverse: \EMI.creditCard)
    var emis: [EMI] = []

    init(id: UUID = UUID(), name: String, creditLimit: Decimal, statementDay: Int = 1,
         dueDay: Int = 20, annualInterestRate: Decimal = 0) {
        self.id = id; self.name = name; self.creditLimit = creditLimit
        self.statementDay = statementDay; self.dueDay = dueDay
        self.annualInterestRate = annualInterestRate
    }
}

@Model
final class SavingsGoal {
    @Attribute(.unique) var id: UUID
    var name: String
    var targetAmount: Decimal
    var savedAmount: Decimal
    var targetDate: Date?
    var iconName: String
    var colorHex: String
    var isCompleted: Bool
    var account: Account?

    init(id: UUID = UUID(), name: String, targetAmount: Decimal, savedAmount: Decimal = 0,
         targetDate: Date? = nil, iconName: String = "target", colorHex: String = "#34C759") {
        self.id = id; self.name = name; self.targetAmount = targetAmount
        self.savedAmount = savedAmount; self.targetDate = targetDate
        self.iconName = iconName; self.colorHex = colorHex; self.isCompleted = false
    }
}

@Model
final class Asset {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String               // property / vehicle / investment / other
    var currentValue: Decimal
    var purchaseValue: Decimal
    var purchaseDate: Date?
    var type: AssetType {
        get { AssetType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }
    var notes: String
    var updatedAt: Date = Date()

    init(id: UUID = UUID(), name: String, typeRaw: String = "other",
         currentValue: Decimal, purchaseValue: Decimal = 0, notes: String = "") {
        self.id = id; self.name = name; self.typeRaw = typeRaw
        self.currentValue = currentValue; self.purchaseValue = purchaseValue; self.notes = notes
    }
}

@Model
final class Liability {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String
    var outstandingAmount: Decimal
    var annualInterestRate: Decimal
    var notes: String
    var type: LiabilityType {
        get { LiabilityType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), name: String, typeRaw: String = "other",
         outstandingAmount: Decimal, annualInterestRate: Decimal = 0, notes: String = "") {
        self.id = id; self.name = name; self.typeRaw = typeRaw
        self.outstandingAmount = outstandingAmount
        self.annualInterestRate = annualInterestRate; self.notes = notes
    }
}

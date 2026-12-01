import Foundation
import SwiftData

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String
    var openingBalance: Decimal
    var currencyCode: String
    var colorHex: String
    var iconName: String
    var isArchived: Bool
    var includeInNetWorth: Bool
    var sortOrder: Int
    var createdAt: Date
    /// Last 3–4 digits of the bank account / card number, used to match imported SMS alerts.
    var last4: String = ""

    // Deleting an account removes its own transactions. Incoming transfers from
    // other accounts are removed by AccountService (a transfer without a
    // destination would be invalid), so the rule here is nullify.
    @Relationship(deleteRule: .cascade, inverse: \Transaction.account)
    var transactions: [Transaction] = []
    @Relationship(deleteRule: .nullify, inverse: \Transaction.destinationAccount)
    var incomingTransfers: [Transaction] = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringTransaction.account)
    var recurringTransactions: [RecurringTransaction] = []
    @Relationship(deleteRule: .nullify, inverse: \Subscription.account)
    var subscriptions: [Subscription] = []
    @Relationship(deleteRule: .nullify, inverse: \Loan.account)
    var loans: [Loan] = []
    @Relationship(deleteRule: .cascade, inverse: \CreditCard.account)
    var creditCard: CreditCard?
    @Relationship(deleteRule: .nullify, inverse: \SavingsGoal.account)
    var savingsGoals: [SavingsGoal] = []

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), name: String, type: AccountType, openingBalance: Decimal = 0,
         currencyCode: String, colorHex: String = "#0A84FF", iconName: String? = nil,
         includeInNetWorth: Bool = true, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.typeRaw = type.rawValue
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.colorHex = colorHex
        self.iconName = iconName ?? type.defaultIcon
        self.isArchived = false
        self.includeInNetWorth = includeInNetWorth
        self.sortOrder = sortOrder
        self.createdAt = Date()
    }
}

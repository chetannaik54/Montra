import Foundation
import SwiftData

@Model
final class Transaction {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    /// Always positive. Direction is determined by `kind`.
    var amount: Decimal
    var date: Date
    var note: String
    var payee: String
    var createdAt: Date
    var updatedAt: Date

    var account: Account?
    var destinationAccount: Account?
    var category: Category?
    var subcategory: Subcategory?
    var recurringSource: RecurringTransaction?

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var value: TransactionValue {
        TransactionValue(id: id, kind: kind, amount: amount, date: date,
                         accountID: account?.id, destinationAccountID: destinationAccount?.id,
                         categoryID: category?.id, payee: payee, isScheduled: recurringSource != nil)
    }

    init(id: UUID = UUID(), kind: TransactionKind, amount: Decimal, date: Date = Date(),
         note: String = "", payee: String = "", account: Account? = nil,
         destinationAccount: Account? = nil, category: Category? = nil,
         subcategory: Subcategory? = nil) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.date = date
        self.note = note
        self.payee = payee
        self.createdAt = Date()
        self.updatedAt = Date()
        self.account = account
        self.destinationAccount = destinationAccount
        self.category = category
        self.subcategory = subcategory
    }
}

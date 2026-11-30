import Foundation
import SwiftData

@Model
final class Budget {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var periodRaw: String
    var startDate: Date
    /// Fraction (0...1) at which the budget switches to "warning".
    var warningThreshold: Decimal
    var isActive: Bool
    var createdAt: Date
    /// nil = overall budget across all expense categories.
    var category: Category?

    var period: BudgetPeriod {
        get { BudgetPeriod(rawValue: periodRaw) ?? .monthly }
        set { periodRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), amount: Decimal, period: BudgetPeriod = .monthly,
         category: Category? = nil, startDate: Date = Date(),
         warningThreshold: Decimal = Decimal(string: "0.8")!) {
        self.id = id
        self.amount = amount
        self.periodRaw = period.rawValue
        self.startDate = startDate
        self.warningThreshold = warningThreshold
        self.isActive = true
        self.createdAt = Date()
        self.category = category
    }
}

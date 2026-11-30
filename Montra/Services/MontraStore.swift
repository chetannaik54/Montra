import Foundation
import Observation
import SwiftData

/// Single access point for persistence. ViewModels call `save()` after mutating;
/// `changeToken` lets views refresh their view models.
@MainActor
@Observable
final class MontraStore {
    let container: ModelContainer
    private(set) var changeToken = 0

    var context: ModelContext { container.mainContext }

    init(container: ModelContainer) {
        self.container = container
        container.mainContext.autosaveEnabled = false   // explicit, validated saves only
    }

    func save() throws {
        do {
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            throw error
        }
        changeToken &+= 1
    }

    /// Returns the single settings row, creating (and seeding defaults) on first run.
    @discardableResult
    func bootstrap() throws -> FinancialSettings {
        let all = try context.fetch(FetchDescriptor<FinancialSettings>())
        let settings: FinancialSettings
        if let first = all.first {
            settings = first
        } else {
            settings = FinancialSettings()
            context.insert(settings)
            try context.save()
        }
        try DefaultDataSeeder.seedIfNeeded(context: context, settings: settings)
        changeToken &+= 1
        return settings
    }

    func settings() -> FinancialSettings {
        if let s = try? context.fetch(FetchDescriptor<FinancialSettings>()).first { return s }
        return (try? bootstrap()) ?? FinancialSettings()
    }

    var currencyCode: String { settings().currencyCode }

    /// Permanently deletes everything and re-seeds defaults.
    func eraseAll() throws {
        try context.delete(model: Transaction.self)
        try context.delete(model: Budget.self)
        try context.delete(model: Subcategory.self)
        try context.delete(model: Category.self)
        try context.delete(model: RecurringTransaction.self)
        try context.delete(model: Subscription.self)
        try context.delete(model: EMI.self)
        try context.delete(model: Loan.self)
        try context.delete(model: CreditCard.self)
        try context.delete(model: SavingsGoal.self)
        try context.delete(model: Asset.self)
        try context.delete(model: Liability.self)
        try context.delete(model: Account.self)
        try context.delete(model: FinancialSettings.self)
        try context.save()
        try bootstrap()
    }
}

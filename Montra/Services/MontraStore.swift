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
        try context.deleteAll(Transaction.self)
        try context.deleteAll(Budget.self)
        try context.deleteAll(Subcategory.self)
        try context.deleteAll(Category.self)
        try context.deleteAll(RecurringTransaction.self)
        try context.deleteAll(Subscription.self)
        try context.deleteAll(EMI.self)
        try context.deleteAll(Loan.self)
        try context.deleteAll(CreditCard.self)
        try context.deleteAll(SavingsGoal.self)
        try context.deleteAll(Asset.self)
        try context.deleteAll(Liability.self)
        try context.deleteAll(SMSImport.self)
        try context.deleteAll(Account.self)
        try context.deleteAll(FinancialSettings.self)
        try context.save()
        try bootstrap()
    }
}

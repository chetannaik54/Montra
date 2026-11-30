import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class BudgetsViewModel {
    private let store: MontraStore
    var rows: [BudgetRow] = []
    var currencyCode = "USD"
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        do {
            currencyCode = store.currencyCode
            let budgets = try store.context.fetch(FetchDescriptor<Budget>())
            let transactions = try store.context.fetch(FetchDescriptor<Transaction>())
            rows = Snapshots.budgetRows(budgets, transactions: transactions, now: now)
        } catch { errorMessage = error.localizedDescription }
    }

    func delete(_ budget: Budget) {
        store.context.delete(budget)
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }
}

@MainActor
@Observable
final class BudgetFormViewModel {
    private let store: MontraStore
    let editing: Budget?
    var amountText = ""
    var period: BudgetPeriod = .monthly
    var categoryID: UUID?          // nil = overall
    var warningPercent: Double = 80
    var errorMessage: String?
    private(set) var categories: [Category] = []

    init(store: MontraStore, editing: Budget? = nil) {
        self.store = store
        self.editing = editing
        categories = ((try? store.context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []).filter { $0.kind == .expense }
        if let b = editing {
            amountText = Money.editableString(b.amount)
            period = b.period; categoryID = b.category?.id
            warningPercent = Money.double(b.warningThreshold) * 100
        }
    }

    var currencyCode: String { store.currencyCode }

    func save() -> Bool {
        guard let amount = Money.parsePositive(amountText)
                ?? Money.fromCanonical(amountText).flatMap({ $0 > 0 && Money.rounded($0) == $0 ? $0 : nil }) else {
            errorMessage = ValidationError.invalidBudget.localizedDescription
            return false
        }
        do {
            let all = try store.context.fetch(FetchDescriptor<Budget>())
            if all.contains(where: { $0.id != editing?.id && $0.isActive && $0.period == period && $0.category?.id == categoryID }) {
                errorMessage = "A \(period.title.lowercased()) budget for this category already exists."
                return false
            }
            let category = categories.first { $0.id == categoryID }
            let threshold = Decimal(Int(warningPercent.rounded())) / 100
            if let b = editing {
                b.amount = amount; b.period = period; b.category = category; b.warningThreshold = threshold
            } else {
                let b = Budget(amount: amount, period: period, warningThreshold: threshold)
                store.context.insert(b)
                b.category = category
            }
            try store.save()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

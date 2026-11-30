import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class DashboardViewModel {
    private let store: MontraStore
    var accountRows: [AccountRow] = []
    var netBalance: Decimal = 0
    var monthTotals = PeriodTotals()
    var recent: [Transaction] = []
    var budgetRows: [BudgetRow] = []
    var topSpending: [CategorySlice] = []
    var currencyCode = "USD"
    var errorMessage: String?

    init(store: MontraStore) { self.store = store }

    func reload(now: Date = Date()) {
        do {
            let ctx = store.context
            currencyCode = store.currencyCode
            let accounts = try ctx.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]))
                .filter { !$0.isArchived }
            let transactions = try ctx.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
            let categories = try ctx.fetch(FetchDescriptor<Category>())
            let budgets = try ctx.fetch(FetchDescriptor<Budget>())

            accountRows = Snapshots.accountRows(accounts, transactions: transactions)
            netBalance = accountRows.filter(\.account.includeInNetWorth).reduce(0) { $0 + $1.balance }

            let month = Calendar.current.dateInterval(of: .month, for: now)
            let values = transactions.map(\.value)
            monthTotals = FinanceCalculator.totals(values, in: month)
            topSpending = Array(Snapshots.slices(FinanceCalculator.spendingByCategory(values, in: month), categories: categories).prefix(5))
            recent = Array(transactions.prefix(5))
            budgetRows = Array(Snapshots.budgetRows(budgets, transactions: transactions, now: now).prefix(3))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

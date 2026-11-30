import Foundation

struct AccountRow: Identifiable {
    let account: Account
    let balance: Decimal
    var id: UUID { account.id }
}

struct BudgetRow: Identifiable {
    let budget: Budget
    let progress: BudgetProgress
    let interval: DateInterval
    var id: UUID { budget.id }
    var title: String { budget.category?.name ?? "All Expenses" }
}

struct CategorySlice: Identifiable, Equatable {
    let id: String
    let name: String
    let colorHex: String
    let total: Decimal
}

enum Snapshots {
    /// Account rows with computed balances (single pass over transactions).
    static func accountRows(_ accounts: [Account], transactions: [Transaction]) -> [AccountRow] {
        let openings = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) })
        let balances = FinanceCalculator.balances(openings: openings, transactions: transactions.map(\.value))
        return accounts.map { AccountRow(account: $0, balance: balances[$0.id] ?? $0.openingBalance) }
    }

    static func budgetRows(_ budgets: [Budget], transactions: [Transaction], now: Date,
                           calendar: Calendar = .current) -> [BudgetRow] {
        let values = transactions.map(\.value)
        return budgets.filter(\.isActive).map { b in
            let interval = b.period.interval(containing: now, calendar: calendar)
            let spent = FinanceCalculator.spent(values, in: interval,
                                                categoryIDs: b.category.map { Set([$0.id]) })
            let progress = FinanceCalculator.budgetProgress(limit: b.amount, spent: spent,
                                                            warningThreshold: b.warningThreshold)
            return BudgetRow(budget: b, progress: progress, interval: interval)
        }
        .sorted { $0.progress.fraction > $1.progress.fraction }
    }

    static func slices(_ spend: [CategorySpend], categories: [Category]) -> [CategorySlice] {
        let byID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        return spend.map { s in
            if let id = s.categoryID, let c = byID[id] {
                return CategorySlice(id: id.uuidString, name: c.name, colorHex: c.colorHex, total: s.total)
            }
            return CategorySlice(id: "uncategorized", name: "Uncategorized", colorHex: "#8E8E93", total: s.total)
        }
    }
}

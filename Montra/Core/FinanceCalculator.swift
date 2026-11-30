import Foundation

/// Pure, side-effect-free financial calculations.
enum FinanceCalculator {

    // MARK: Balances

    /// Current balance for every account:
    /// opening + income − expense − transfers out + transfers in.
    static func balances(openings: [UUID: Decimal], transactions: [TransactionValue]) -> [UUID: Decimal] {
        var result = openings
        func add(_ amount: Decimal, to id: UUID?) {
            guard let id, let current = result[id] else { return }
            result[id] = current + amount
        }
        for t in transactions {
            switch t.kind {
            case .income:
                add(t.amount, to: t.accountID)
            case .expense:
                add(-t.amount, to: t.accountID)
            case .transfer:
                add(-t.amount, to: t.accountID)
                add(t.amount, to: t.destinationAccountID)
            }
        }
        return result
    }

    static func balance(accountID: UUID, opening: Decimal, transactions: [TransactionValue]) -> Decimal {
        balances(openings: [accountID: opening], transactions: transactions)[accountID] ?? opening
    }

    static func total(_ balances: [UUID: Decimal], including ids: Set<UUID>) -> Decimal {
        balances.reduce(Decimal(0)) { ids.contains($1.key) ? $0 + $1.value : $0 }
    }

    // MARK: Period totals

    private static func inRange(_ date: Date, _ interval: DateInterval?) -> Bool {
        guard let interval else { return true }
        return date >= interval.start && date < interval.end
    }

    /// Income and expense totals; transfers are excluded (they are not income/spend).
    static func totals(_ transactions: [TransactionValue], in interval: DateInterval? = nil) -> PeriodTotals {
        var totals = PeriodTotals()
        for t in transactions where inRange(t.date, interval) {
            switch t.kind {
            case .income: totals.income += t.amount
            case .expense: totals.expense += t.amount
            case .transfer: break
            }
        }
        return totals
    }

    // MARK: Spending

    static func spendingByCategory(_ transactions: [TransactionValue], in interval: DateInterval?) -> [CategorySpend] {
        var sums: [UUID?: Decimal] = [:]
        for t in transactions where t.kind == .expense && inRange(t.date, interval) {
            sums[t.categoryID, default: 0] += t.amount
        }
        return sums.map { CategorySpend(categoryID: $0.key, total: $0.value) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : ($0.categoryID?.uuidString ?? "") < ($1.categoryID?.uuidString ?? "") }
    }

    static func spent(_ transactions: [TransactionValue], in interval: DateInterval,
                      categoryIDs: Set<UUID>?) -> Decimal {
        transactions.reduce(Decimal(0)) { sum, t in
            guard t.kind == .expense, inRange(t.date, interval) else { return sum }
            if let categoryIDs {
                guard let c = t.categoryID, categoryIDs.contains(c) else { return sum }
            }
            return sum + t.amount
        }
    }

    // MARK: Budgets

    static func budgetProgress(limit: Decimal, spent: Decimal,
                               warningThreshold: Decimal = Decimal(string: "0.8")!) -> BudgetProgress {
        let fraction: Decimal
        if limit > 0 {
            fraction = Money.rounded(spent / limit, scale: 4)
        } else {
            fraction = spent > 0 ? 1 : 0
        }
        let status: BudgetStatus
        if spent > limit { status = .exceeded }
        else if fraction >= warningThreshold { status = .warning }
        else { status = .onTrack }
        return BudgetProgress(limit: limit, spent: spent, fraction: fraction, status: status)
    }

    // MARK: Trends

    /// Income/expense per calendar month for `months` months ending with the month containing `date`.
    static func monthlySeries(_ transactions: [TransactionValue], months: Int, endingAt date: Date,
                              calendar: Calendar = .current) -> [MonthlyPoint] {
        guard months > 0,
              let currentMonth = calendar.dateInterval(of: .month, for: date) else { return [] }
        var points: [MonthlyPoint] = []
        for offset in stride(from: months - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .month, value: -offset, to: currentMonth.start),
                  let interval = calendar.dateInterval(of: .month, for: start) else { continue }
            let t = totals(transactions, in: interval)
            points.append(MonthlyPoint(monthStart: interval.start, income: t.income, expense: t.expense))
        }
        return points
    }
}

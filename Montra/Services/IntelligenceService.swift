import Foundation
import SwiftData

struct IntelligenceReport {
    var health: HealthScore
    var inputs: HealthInputs
    var insights: [Insight]
    var categoryChanges: [(name: String, change: CategoryChange)]
    var unusual: [UnusualTransaction]
    var topPayees: [PayeeTotal]
    var recurringCandidates: [RecurringCandidate]
    var avgDailySpend: Decimal
    var limitedData: Bool
}

enum IntelligenceService {
    static let liquidTypes: Set<AccountType> = [.cash, .bank, .savings, .wallet]

    /// Average income/expense of up to 3 complete months before `now` (or month-to-date if no history).
    static func recentAverages(_ txs: [TransactionValue], now: Date, calendar: Calendar = .current) -> (income: Decimal, expense: Decimal, months: Int) {
        guard let currentMonth = calendar.dateInterval(of: .month, for: now), let earliest = txs.map(\.date).min() else { return (0, 0, 0) }
        var intervals: [DateInterval] = []
        for k in 1...3 {
            guard let start = calendar.date(byAdding: .month, value: -k, to: currentMonth.start),
                  let i = calendar.dateInterval(of: .month, for: start), i.end > earliest else { continue }
            intervals.append(i)
        }
        if intervals.isEmpty {
            let t = FinanceCalculator.totals(txs, in: currentMonth)
            return (t.income, t.expense, 0)
        }
        let n = Decimal(intervals.count)
        let totals = intervals.map { FinanceCalculator.totals(txs, in: $0) }
        return (Money.rounded(totals.reduce(0) { $0 + $1.income } / n), Money.rounded(totals.reduce(0) { $0 + $1.expense } / n), intervals.count)
    }

    @MainActor
    static func report(context: ModelContext, now: Date = Date(), calendar: Calendar = .current, currencyCode: String) throws -> IntelligenceReport {
        let txModels = try context.fetch(FetchDescriptor<Transaction>())
        let txs = txModels.map(\.value)
        let accounts = try context.fetch(FetchDescriptor<Account>()).filter { !$0.isArchived }
        let categories = try context.fetch(FetchDescriptor<Category>())
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let loans = try context.fetch(FetchDescriptor<Loan>()).filter { !$0.isClosed }
        let assets = try context.fetch(FetchDescriptor<Asset>())
        let liabilities = try context.fetch(FetchDescriptor<Liability>())

        let balances = FinanceCalculator.balances(openings: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) }), transactions: txs)
        let liquid = accounts.filter { liquidTypes.contains($0.type) }.reduce(Decimal(0)) { $0 + (balances[$1.id] ?? 0) }
        let avg = recentAverages(txs, now: now, calendar: calendar)
        let debtPayments = loans.reduce(Decimal(0)) { sum, l in sum + (l.emis.filter { !$0.isPaid }.min { $0.dueDate < $1.dueDate }?.amount ?? 0) }

        let nw = NetWorthCalculator.compute(accountBalances: accounts.filter(\.includeInNetWorth).compactMap { balances[$0.id] },
                                            assetValues: assets.map(\.currentValue), liabilityValues: liabilities.map(\.outstandingAmount),
                                            loanOutstanding: loans.reduce(0) { $0 + LoanService.outstandingPrincipal($1) })
        let budgetRows = Snapshots.budgetRows(budgets, transactions: txModels, now: now, calendar: calendar)
        let inputs = HealthInputs(monthlyIncome: avg.income, monthlyExpense: avg.expense, liquidBalance: liquid,
                                  monthlyDebtPayments: debtPayments, budgetsTotal: budgetRows.count,
                                  budgetsExceeded: budgetRows.filter { $0.progress.status == .exceeded }.count, netWorth: nw.net)
        let health = FinancialHealthCalculator.score(inputs)

        let month = calendar.dateInterval(of: .month, for: now) ?? DateInterval(start: now, duration: 0)
        let prevStart = calendar.date(byAdding: .month, value: -1, to: month.start) ?? month.start
        let prev = calendar.dateInterval(of: .month, for: prevStart) ?? month
        let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let changes = SpendingAnalyzer.categoryChanges(txs, current: month, previous: prev)
            .map { (name: $0.categoryID.flatMap { names[$0] } ?? "Uncategorized", change: $0) }
        let unusual = SpendingAnalyzer.unusual(txs, in: month)
        let payees = SpendingAnalyzer.topPayees(txs, in: month)
        let candidates = SpendingAnalyzer.recurringCandidates(txs, calendar: calendar)
        let daily = SpendingAnalyzer.averageDailySpend(txs, in: month, now: now, calendar: calendar)

        let insights = makeInsights(health: health, inputs: inputs, changes: changes, unusual: unusual, candidates: candidates,
                                    budgets: budgetRows, currencyCode: currencyCode)
        return IntelligenceReport(health: health, inputs: inputs, insights: insights, categoryChanges: changes, unusual: unusual,
                                  topPayees: payees, recurringCandidates: candidates, avgDailySpend: daily, limitedData: avg.months == 0)
    }

    static func makeInsights(health: HealthScore, inputs: HealthInputs, changes: [(name: String, change: CategoryChange)],
                             unusual: [UnusualTransaction], candidates: [RecurringCandidate], budgets: [BudgetRow],
                             currencyCode: String) -> [Insight] {
        var out: [Insight] = []
        func money(_ d: Decimal) -> String { Money.format(d, currencyCode: currencyCode) }

        if inputs.monthlyIncome > 0, inputs.monthlyExpense > inputs.monthlyIncome {
            out.append(.init(id: "overspend", severity: .critical, title: "Spending exceeds income",
                             detail: "You spend \(money(inputs.monthlyExpense)) a month on average against \(money(inputs.monthlyIncome)) income."))
        }
        for b in budgets where b.progress.status == .exceeded {
            out.append(.init(id: "budget-\(b.id)", severity: .warning, title: "\(b.title) budget exceeded",
                             detail: "Over by \(money(-b.progress.remaining))."))
        }
        for b in budgets where b.progress.status == .warning {
            out.append(.init(id: "budget-warn-\(b.id)", severity: .info, title: "\(b.title) budget at \(Money.percent(b.progress.fraction))",
                             detail: "\(money(b.progress.remaining)) left this \(b.budget.period.rawValue.dropLast(2))."))
        }
        for c in changes.prefix(5) {
            guard let pct = c.change.percentChange, pct >= Decimal(string: "0.25")!, c.change.delta >= 20 else { continue }
            out.append(.init(id: "up-\(c.name)", severity: .warning, title: "\(c.name) spending is up \(Money.percent(pct))",
                             detail: "\(money(c.change.current)) this month vs \(money(c.change.previous)) last month."))
        }
        if !unusual.isEmpty {
            out.append(.init(id: "unusual", severity: .info, title: "\(unusual.count) unusually large expense\(unusual.count == 1 ? "" : "s")",
                             detail: "Each is more than 3× the typical amount for its category."))
        }
        for c in candidates.prefix(3) {
            out.append(.init(id: "recurring-\(c.payee)", severity: .info, title: "\(c.payee) looks like a recurring bill",
                             detail: "\(money(c.typicalAmount)) about monthly. Add it under Recurring or Subscriptions to get reminders."))
        }
        if let ef = health.components.first(where: { $0.kind == .emergencyFund }), ef.score < 50 {
            out.append(.init(id: "emergency", severity: .warning, title: "Build your emergency fund", detail: ef.detail))
        }
        if let s = health.components.first(where: { $0.kind == .savingsRate }), s.score >= 100 {
            out.append(.init(id: "saving-well", severity: .positive, title: "Great savings rate", detail: s.detail))
        }
        return out.sorted { $0.severity.rawValue > $1.severity.rawValue }
    }

    /// Everything dated in the next `days` days that moves money.
    @MainActor
    static func scheduledEvents(context: ModelContext, now: Date, days: Int, calendar: Calendar = .current) throws -> [ScheduledEvent] {
        let end = calendar.date(byAdding: .day, value: days, to: now) ?? now
        var events: [ScheduledEvent] = []
        for r in try context.fetch(FetchDescriptor<RecurringTransaction>()) where r.isActive && r.account != nil {
            let dates = RecurrenceCalculator.occurrences(start: r.startDate, frequency: r.frequency, notBefore: max(r.nextDueDate, now),
                                                         through: end, endDate: r.endDate, calendar: calendar)
            for d in dates { events.append(.init(date: d, amount: r.kind == .income ? r.amount : -r.amount, label: r.title)) }
        }
        for s in try context.fetch(FetchDescriptor<Subscription>()) where s.isActive && s.account != nil {
            let dates = RecurrenceCalculator.occurrences(start: s.nextBillingDate, frequency: s.billingCycle, notBefore: max(s.nextBillingDate, now),
                                                         through: end, calendar: calendar)
            for d in dates { events.append(.init(date: d, amount: -s.amount, label: s.name)) }
        }
        for loan in try context.fetch(FetchDescriptor<Loan>()) where !loan.isClosed {
            for e in loan.emis where !e.isPaid && e.dueDate >= calendar.startOfDay(for: now) && e.dueDate <= end {
                events.append(.init(date: e.dueDate, amount: -e.amount, label: loan.name))
            }
        }
        return events.sorted { $0.date < $1.date }
    }

    @MainActor
    static func forecast(context: ModelContext, days: Int, now: Date = Date(), calendar: Calendar = .current) throws -> CashFlowForecast {
        let txs = try context.fetch(FetchDescriptor<Transaction>()).map(\.value)
        let accounts = try context.fetch(FetchDescriptor<Account>()).filter { !$0.isArchived && liquidTypes.contains($0.type) }
        let balances = FinanceCalculator.balances(openings: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.openingBalance) }), transactions: txs)
        let start = balances.values.reduce(0, +)
        let events = try scheduledEvents(context: context, now: now, days: days, calendar: calendar)
        return CashFlowForecaster.forecast(startingBalance: start, history: txs, events: events, days: days, now: now, calendar: calendar)
    }
}

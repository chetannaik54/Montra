import XCTest
@testable import Montra

final class FinanceCalculatorTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()
    let a = UUID(), b = UUID(), food = UUID(), fun = UUID()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    func tx(_ k: TransactionKind, _ amt: String, _ d: Date, from: UUID? = nil, to: UUID? = nil, cat: UUID? = nil) -> TransactionValue {
        TransactionValue(kind: k, amount: dec(amt), date: d, accountID: from, destinationAccountID: to, categoryID: cat)
    }

    // MARK: balances
    func testBalanceIncomeExpense() {
        let txs = [tx(.income, "1000.00", date(2025, 1, 1), from: a),
                   tx(.expense, "250.75", date(2025, 1, 2), from: a),
                   tx(.expense, "49.25", date(2025, 1, 3), from: a)]
        XCTAssertEqual(FinanceCalculator.balance(accountID: a, opening: dec("100"), transactions: txs), dec("800"))
    }

    func testTransferMovesMoneyBetweenAccountsAndConservesTotal() {
        let txs = [tx(.transfer, "300", date(2025, 1, 1), from: a, to: b)]
        let r = FinanceCalculator.balances(openings: [a: 1000, b: 50], transactions: txs)
        XCTAssertEqual(r[a], 700)
        XCTAssertEqual(r[b], 350)
        XCTAssertEqual(FinanceCalculator.total(r, including: [a, b]), 1050)
    }

    func testNegativeOpeningBalanceForCreditAccounts() {
        XCTAssertEqual(FinanceCalculator.balance(accountID: a, opening: dec("-500"), transactions: [tx(.income, "200", date(2025, 1, 1), from: a)]), dec("-300"))
    }

    func testTransactionsForUnknownAccountsAreIgnored() {
        let r = FinanceCalculator.balances(openings: [a: 10], transactions: [tx(.expense, "5", date(2025, 1, 1), from: b)])
        XCTAssertEqual(r, [a: 10])
    }

    func testCentsDoNotDrift() {
        let txs = (0..<1000).map { _ in tx(.expense, "0.10", date(2025, 1, 1), from: a) }
        XCTAssertEqual(FinanceCalculator.balance(accountID: a, opening: 100, transactions: txs), 0)
    }

    // MARK: totals
    func testTotalsExcludeTransfers() {
        let txs = [tx(.income, "500", date(2025, 2, 1), from: a),
                   tx(.expense, "120.50", date(2025, 2, 2), from: a),
                   tx(.transfer, "999", date(2025, 2, 3), from: a, to: b)]
        let t = FinanceCalculator.totals(txs)
        XCTAssertEqual(t.income, 500)
        XCTAssertEqual(t.expense, dec("120.50"))
        XCTAssertEqual(t.net, dec("379.50"))
    }

    func testTotalsRespectHalfOpenInterval() {
        let feb = DateInterval(start: date(2025, 2, 1, 0), end: date(2025, 3, 1, 0))
        let txs = [tx(.expense, "1", date(2025, 1, 31, 23)),
                   tx(.expense, "2", date(2025, 2, 1, 0)),
                   tx(.expense, "4", date(2025, 2, 28, 23)),
                   tx(.expense, "8", date(2025, 3, 1, 0))]
        XCTAssertEqual(FinanceCalculator.totals(txs, in: feb).expense, 6)
    }

    func testSavingsRate() {
        var t = PeriodTotals(income: 1000, expense: 750)
        XCTAssertEqual(t.savingsRate, dec("0.25"))
        t = PeriodTotals(income: 0, expense: 10)
        XCTAssertNil(t.savingsRate)
        t = PeriodTotals(income: 1000, expense: 1200)
        XCTAssertEqual(t.savingsRate, dec("-0.2"))
    }

    // MARK: spending
    func testSpendingByCategorySortedDescendingAndUncategorizedGrouped() {
        let txs = [tx(.expense, "10", date(2025, 1, 1), from: a, cat: food),
                   tx(.expense, "30", date(2025, 1, 2), from: a, cat: fun),
                   tx(.expense, "15", date(2025, 1, 3), from: a, cat: food),
                   tx(.expense, "5", date(2025, 1, 4), from: a),
                   tx(.income, "999", date(2025, 1, 5), from: a, cat: food)]
        let r = FinanceCalculator.spendingByCategory(txs, in: nil)
        XCTAssertEqual(r.map(\.total), [30, 25, 5])
        XCTAssertEqual(r[0].categoryID, fun)
        XCTAssertNil(r[2].categoryID)
    }

    // MARK: budgets
    func testBudgetStatuses() {
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 100, spent: 50).status, .onTrack)
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 100, spent: 80).status, .warning)
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 100, spent: 100).status, .warning)
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 100, spent: dec("100.01")).status, .exceeded)
    }

    func testBudgetProgressValues() {
        let p = FinanceCalculator.budgetProgress(limit: 200, spent: 50)
        XCTAssertEqual(p.fraction, dec("0.25"))
        XCTAssertEqual(p.remaining, 150)
        XCTAssertEqual(p.clampedFraction, 0.25, accuracy: 0.0001)
        let over = FinanceCalculator.budgetProgress(limit: 100, spent: 150)
        XCTAssertEqual(over.remaining, -50)
        XCTAssertEqual(over.clampedFraction, 1.0)
    }

    func testBudgetCustomThresholdAndZeroLimit() {
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 100, spent: 55, warningThreshold: dec("0.5")).status, .warning)
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 0, spent: 0).status, .onTrack)
        XCTAssertEqual(FinanceCalculator.budgetProgress(limit: 0, spent: 1).status, .exceeded)
    }

    func testSpentFiltersByCategoryAndPeriod() {
        let month = BudgetPeriod.monthly.interval(containing: date(2025, 2, 15), calendar: cal)
        let txs = [tx(.expense, "10", date(2025, 2, 1), from: a, cat: food),
                   tx(.expense, "20", date(2025, 2, 28), from: a, cat: fun),
                   tx(.expense, "40", date(2025, 3, 1), from: a, cat: food),
                   tx(.income, "100", date(2025, 2, 2), from: a, cat: food)]
        XCTAssertEqual(FinanceCalculator.spent(txs, in: month, categoryIDs: [food]), 10)
        XCTAssertEqual(FinanceCalculator.spent(txs, in: month, categoryIDs: nil), 30)
    }

    func testBudgetPeriodIntervals() {
        let wk = BudgetPeriod.weekly.interval(containing: date(2025, 2, 12), calendar: cal)   // Wed
        XCTAssertEqual(wk.start, date(2025, 2, 10, 0))
        XCTAssertEqual(wk.end, date(2025, 2, 17, 0))
        let yr = BudgetPeriod.yearly.interval(containing: date(2025, 6, 1), calendar: cal)
        XCTAssertEqual(yr.start, date(2025, 1, 1, 0))
        XCTAssertEqual(yr.end, date(2026, 1, 1, 0))
        let leapFeb = BudgetPeriod.monthly.interval(containing: date(2024, 2, 10), calendar: cal)
        XCTAssertEqual(leapFeb.end.timeIntervalSince(leapFeb.start), 29 * 86_400)
    }

    // MARK: trends
    func testMonthlySeriesAcrossYearBoundary() {
        let txs = [tx(.income, "100", date(2024, 11, 5), from: a),
                   tx(.expense, "40", date(2024, 12, 5), from: a),
                   tx(.expense, "10", date(2025, 1, 5), from: a),
                   tx(.transfer, "500", date(2025, 1, 6), from: a, to: b)]
        let s = FinanceCalculator.monthlySeries(txs, months: 3, endingAt: date(2025, 1, 20), calendar: cal)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.map(\.monthStart), [date(2024, 11, 1, 0), date(2024, 12, 1, 0), date(2025, 1, 1, 0)])
        XCTAssertEqual(s.map(\.income), [100, 0, 0])
        XCTAssertEqual(s.map(\.expense), [0, 40, 10])
    }

    func testMonthlySeriesZeroMonths() {
        XCTAssertTrue(FinanceCalculator.monthlySeries([], months: 0, endingAt: Date()).isEmpty)
    }
}

import XCTest
import SwiftData
@testable import Montra

final class SpendingAnalyzerTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    let food = UUID(), fun = UUID()
    func exp(_ amt: String, _ d: Date, cat: UUID? = nil, payee: String = "", scheduled: Bool = false) -> TransactionValue {
        TransactionValue(kind: .expense, amount: dec(amt), date: d, accountID: UUID(), categoryID: cat, payee: payee, isScheduled: scheduled)
    }

    func testMedian() {
        XCTAssertEqual(SpendingAnalyzer.median([]), 0)
        XCTAssertEqual(SpendingAnalyzer.median([5]), 5)
        XCTAssertEqual(SpendingAnalyzer.median([9, 1, 5]), 5)
        XCTAssertEqual(SpendingAnalyzer.median([1, 2, 3, 4]), dec("2.5"))
    }
    func testCategoryChanges() {
        let cur = DateInterval(start: date(2025, 3, 1), end: date(2025, 4, 1)), prev = DateInterval(start: date(2025, 2, 1), end: date(2025, 3, 1))
        let txs = [exp("150", date(2025, 3, 5), cat: food), exp("100", date(2025, 2, 5), cat: food),
                   exp("30", date(2025, 3, 6), cat: fun), exp("200", date(2025, 2, 7), cat: UUID()),
                   TransactionValue(kind: .income, amount: 999, date: date(2025, 3, 2))]
        let r = SpendingAnalyzer.categoryChanges(txs, current: cur, previous: prev)
        XCTAssertEqual(r.count, 3)
        XCTAssertEqual(r[0].delta, -200)                       // largest absolute change first
        let f = r.first { $0.categoryID == food }!
        XCTAssertEqual(f.delta, 50); XCTAssertEqual(f.percentChange, dec("0.5"))
        XCTAssertNil(r.first { $0.categoryID == fun }!.percentChange)   // no previous spend
    }
    func testUnusualNeedsHistoryAndRelativeAndAbsoluteExcess() {
        let month = DateInterval(start: date(2025, 3, 1), end: date(2025, 4, 1))
        var txs = (1...6).map { exp("20", date(2025, 2, $0), cat: food) }
        let big = exp("150", date(2025, 3, 10), cat: food)
        let modest = exp("65", date(2025, 3, 11), cat: food)        // > 3x median(20)=60 but excess 45 ≥ 20 → flagged
        let small = exp("10", date(2025, 3, 12), cat: food)
        txs += [big, modest, small]
        let u = SpendingAnalyzer.unusual(txs, in: month)
        XCTAssertEqual(u.map(\.id), [big.id, modest.id])
        XCTAssertEqual(u[0].typical, 20)
        // too little history → nothing flagged
        XCTAssertTrue(SpendingAnalyzer.unusual([exp("20", date(2025, 2, 1), cat: fun), exp("500", date(2025, 3, 10), cat: fun)], in: month).isEmpty)
        // tiny categories don't produce noise (excess < minExcess)
        let cheap = (1...6).map { exp("1", date(2025, 2, $0), cat: fun) } + [exp("5", date(2025, 3, 3), cat: fun)]
        XCTAssertTrue(SpendingAnalyzer.unusual(cheap, in: month).isEmpty)
    }
    func testTopPayeesGroupCaseInsensitively() {
        let m = DateInterval(start: date(2025, 3, 1), end: date(2025, 4, 1))
        let txs = [exp("5", date(2025, 3, 1), payee: "Starbucks"), exp("7", date(2025, 3, 2), payee: "starbucks "), exp("50", date(2025, 3, 3), payee: "Landlord"),
                   exp("3", date(2025, 3, 4), payee: ""), exp("9", date(2025, 4, 4), payee: "Outside")]
        let r = SpendingAnalyzer.topPayees(txs, in: m)
        XCTAssertEqual(r.map(\.payee), ["Landlord", "Starbucks"])
        XCTAssertEqual(r[1].total, 12); XCTAssertEqual(r[1].count, 2)
        XCTAssertEqual(SpendingAnalyzer.topPayees(txs, in: m, limit: 1).count, 1)
    }
    func testAverageDailySpend() {
        let m = DateInterval(start: date(2025, 3, 1), end: date(2025, 4, 1))
        let txs = [exp("100", date(2025, 3, 2)), exp("50", date(2025, 3, 9)), exp("999", date(2025, 3, 20))]
        XCTAssertEqual(SpendingAnalyzer.averageDailySpend(txs, in: m, now: date(2025, 3, 10), calendar: cal), 15)   // 150 / 10 days
        XCTAssertEqual(SpendingAnalyzer.averageDailySpend([], in: m, now: date(2025, 3, 10), calendar: cal), 0)
        XCTAssertEqual(SpendingAnalyzer.averageDailySpend(txs, in: m, now: date(2025, 2, 1), calendar: cal), 0)
    }
    func testRecurringCandidates() {
        let netflix = [exp("15.99", date(2025, 1, 5), payee: "Netflix"), exp("15.99", date(2025, 2, 4), payee: "netflix"), exp("16.49", date(2025, 3, 6), payee: "Netflix")]
        let irregular = [exp("20", date(2025, 1, 1), payee: "Cafe"), exp("20", date(2025, 1, 9), payee: "Cafe"), exp("20", date(2025, 3, 1), payee: "Cafe")]
        let varying = [exp("10", date(2025, 1, 5), payee: "Fuel"), exp("40", date(2025, 2, 5), payee: "Fuel"), exp("90", date(2025, 3, 5), payee: "Fuel")]
        let already = [exp("9", date(2025, 1, 5), payee: "Gym", scheduled: true), exp("9", date(2025, 2, 5), payee: "Gym", scheduled: true), exp("9", date(2025, 3, 5), payee: "Gym", scheduled: true)]
        let twice = [exp("5", date(2025, 1, 5), payee: "Two"), exp("5", date(2025, 2, 5), payee: "Two")]
        let r = SpendingAnalyzer.recurringCandidates(netflix + irregular + varying + already + twice, calendar: cal)
        XCTAssertEqual(r.map { $0.payee.lowercased() }, ["netflix"])
        XCTAssertEqual(r[0].typicalAmount, dec("15.99")); XCTAssertEqual(r[0].occurrences, 3)
        XCTAssertEqual(r[0].expectedNext, date(2025, 4, 6))
    }
}

final class ForecastPortfolioHealthTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    func exp(_ amt: String, _ d: Date, scheduled: Bool = false) -> TransactionValue { TransactionValue(kind: .expense, amount: dec(amt), date: d, isScheduled: scheduled) }

    // MARK: forecast
    func testBaselineExcludesScheduledAndUsesObservedDays() {
        let now = date(2025, 3, 31)
        let txs = [exp("300", date(2025, 3, 1)), exp("300", date(2025, 3, 15)), exp("1000", date(2025, 3, 10), scheduled: true)]
        XCTAssertEqual(CashFlowForecaster.dailyBaseline(txs, now: now, calendar: cal), dec("19.35"))    // 600 / 31 days
        XCTAssertEqual(CashFlowForecaster.dailyBaseline([], now: now, calendar: cal), 0)
        // very short history is spread over at least 7 days
        XCTAssertEqual(CashFlowForecaster.dailyBaseline([exp("70", date(2025, 3, 31))], now: now, calendar: cal), 10)
    }
    func testForecastAppliesBaselineAndEvents() {
        let now = date(2025, 3, 31)
        let history = [exp("70", date(2025, 3, 31))]          // baseline 10/day
        let events = [ScheduledEvent(date: date(2025, 4, 3), amount: 500, label: "Salary"), ScheduledEvent(date: date(2025, 4, 5), amount: -200, label: "Rent")]
        let f = CashFlowForecaster.forecast(startingBalance: 100, history: history, events: events, days: 7, now: now, calendar: cal)
        XCTAssertEqual(f.points.count, 8)
        XCTAssertEqual(f.points[0].balance, 100)
        XCTAssertEqual(f.points[1].balance, 90)               // Apr 1
        XCTAssertEqual(f.points[3].balance, 570)              // Apr 3: 100-30+500
        XCTAssertEqual(f.points[5].balance, 350)              // Apr 5: 550 - 200 = 350 (Apr 4: 560)
        XCTAssertEqual(f.endingBalance, 330)
        XCTAssertEqual(f.scheduledIn, 500); XCTAssertEqual(f.scheduledOut, 200)
        XCTAssertEqual(f.lowestBalance, 80)                   // Apr 2 (100-20)
        XCTAssertNil(f.firstNegativeDate)
    }
    func testForecastDetectsShortfall() {
        let now = date(2025, 3, 31)
        let f = CashFlowForecaster.forecast(startingBalance: 50, history: [exp("70", date(2025, 3, 31))], events: [], days: 10, now: now, calendar: cal)
        XCTAssertEqual(f.firstNegativeDate, cal.startOfDay(for: date(2025, 4, 6)))   // 50 - 6*10 = -10
        XCTAssertEqual(f.lowestBalance, -50)
        let z = CashFlowForecaster.forecast(startingBalance: -5, history: [], events: [], days: 0, now: now, calendar: cal)
        XCTAssertEqual(z.points.count, 1); XCTAssertEqual(z.firstNegativeDate, cal.startOfDay(for: now))
    }

    // MARK: portfolio
    func testPortfolioSummary() {
        let items = [HoldingInput(name: "Fund A", type: .investment, currentValue: 1500, cost: 1000),
                     HoldingInput(name: "Gold", type: .gold, currentValue: 500, cost: 600),
                     HoldingInput(name: "Gift", type: .investment, currentValue: 100, cost: 0)]
        let s = PortfolioCalculator.summary(items)
        XCTAssertEqual(s.totalValue, 2100); XCTAssertEqual(s.totalCost, 1600); XCTAssertEqual(s.gain, 500)
        XCTAssertEqual(s.returnFraction, dec("0.25"))         // (2000-1600)/1600 over holdings with known cost
        XCTAssertEqual(s.holdings.map(\.name), ["Fund A", "Gold", "Gift"])
        XCTAssertEqual(s.holdings[0].returnFraction, dec("0.5")); XCTAssertEqual(s.holdings[1].returnFraction, dec("-0.1667"))
        XCTAssertNil(s.holdings[2].returnFraction)
        XCTAssertEqual(s.holdings.reduce(Decimal(0)) { $0 + $1.weight }.rounded4, 1, accuracy: dec("0.0003"))
        let alloc = PortfolioCalculator.allocationByType(items)
        XCTAssertEqual(alloc.map(\.type), [.investment, .gold]); XCTAssertEqual(alloc[0].value, 1600)
        XCTAssertNil(PortfolioCalculator.summary([]).returnFraction)
    }

    // MARK: health
    func inputs(income: Decimal = 5000, expense: Decimal = 4000, liquid: Decimal = 24_000, debt: Decimal = 0, budgets: Int = 0, exceeded: Int = 0, nw: Decimal = 1000) -> HealthInputs {
        HealthInputs(monthlyIncome: income, monthlyExpense: expense, liquidBalance: liquid, monthlyDebtPayments: debt, budgetsTotal: budgets, budgetsExceeded: exceeded, netWorth: nw)
    }
    func testScaleHelper() {
        XCTAssertEqual(FinancialHealthCalculator.scale(dec("0.1"), low: 0, high: dec("0.2")), 50)
        XCTAssertEqual(FinancialHealthCalculator.scale(-1, low: 0, high: 1), 0)
        XCTAssertEqual(FinancialHealthCalculator.scale(5, low: 0, high: 1), 100)
    }
    func testHealthScoreComponents() {
        let h = FinancialHealthCalculator.score(inputs(income: 5000, expense: 4000, liquid: 24_000))       // savings 20% → 100; 6 months → 100; no debt 100; nw 100
        XCTAssertEqual(h.score, 100); XCTAssertEqual(h.label, "Excellent")
        XCTAssertEqual(h.components.count, 4)                                                              // budgets omitted when none
        let poor = FinancialHealthCalculator.score(inputs(income: 3000, expense: 3500, liquid: 0, debt: 1500, nw: -500))
        XCTAssertEqual(poor.score, 0); XCTAssertEqual(poor.label, "Needs attention")
        let mid = FinancialHealthCalculator.score(inputs(income: 5000, expense: 4500, liquid: 13_500, debt: 1000, budgets: 4, exceeded: 1))
        // savings 10% → 50 (w30), emergency 3 months → 50 (w25), dti 20% → 67 (w20), budgets 75 (w15), nw 100 (w10)
        XCTAssertEqual(mid.components.first { $0.kind == .savingsRate }?.score, 50)
        XCTAssertEqual(mid.components.first { $0.kind == .emergencyFund }?.score, 50)
        XCTAssertEqual(mid.components.first { $0.kind == .debtBurden }?.score, 67)
        XCTAssertEqual(mid.components.first { $0.kind == .budgetAdherence }?.score, 75)
        XCTAssertEqual(mid.score, (50*30 + 50*25 + 67*20 + 75*15 + 100*10 + 50) / 100)
    }
    func testHealthEdgeCases() {
        let noIncome = FinancialHealthCalculator.score(inputs(income: 0, expense: 0, liquid: 100, debt: 0, nw: 100))
        XCTAssertEqual(noIncome.components.first { $0.kind == .savingsRate }?.score, 0)
        XCTAssertEqual(noIncome.components.first { $0.kind == .emergencyFund }?.score, 100)
        let debtNoIncome = FinancialHealthCalculator.score(inputs(income: 0, expense: 100, liquid: 0, debt: 50))
        XCTAssertEqual(debtNoIncome.components.first { $0.kind == .debtBurden }?.score, 0)
        XCTAssertTrue((0...100).contains(FinancialHealthCalculator.score(inputs()).score))
    }
}

private extension Decimal {
    var rounded4: Decimal { Money.rounded(self, scale: 4) }
}
private func XCTAssertEqual(_ a: Decimal, _ b: Decimal, accuracy: Decimal, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertLessThanOrEqual(abs(a - b), accuracy, file: file, line: line)
}

final class NaturalLanguageParserTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    // "now" = Wednesday 2025-03-12 15:00
    lazy var now = date(2025, 3, 12, 15)
    let bank = NamedRef(id: UUID(), name: "HDFC Bank"), cash = NamedRef(id: UUID(), name: "Cash"), wallet = NamedRef(id: UUID(), name: "Cash Wallet")
    let food = CategoryRef(id: UUID(), name: "Food & Dining", kind: .expense, subcategories: [NamedRef(id: UUID(), name: "Coffee"), NamedRef(id: UUID(), name: "Groceries")])
    let transport = CategoryRef(id: UUID(), name: "Transport", kind: .expense, subcategories: [])
    let housing = CategoryRef(id: UUID(), name: "Housing", kind: .expense, subcategories: [])
    let salary = CategoryRef(id: UUID(), name: "Salary", kind: .income, subcategories: [])
    let otherIncome = CategoryRef(id: UUID(), name: "Other Income", kind: .income, subcategories: [])
    var ctx: ParseContext { ParseContext(accounts: [bank, cash, wallet], categories: [food, transport, housing, salary, otherIncome], now: now, calendar: cal) }
    func parse(_ s: String) -> ParsedTransaction? { NaturalLanguageParser.parse(s, context: ctx) }

    func testBasicExpenseWithSubcategoryPayeeAndYesterday() throws {
        let p = try XCTUnwrap(parse("spent 12.50 on coffee at Starbucks yesterday"))
        XCTAssertEqual(p.kind, .expense); XCTAssertEqual(p.amount, dec("12.50"))
        XCTAssertEqual(p.categoryID, food.id); XCTAssertEqual(p.subcategoryID, food.subcategories[0].id)
        XCTAssertEqual(p.payee, "Starbucks")
        XCTAssertEqual(p.date, date(2025, 3, 11))
        XCTAssertGreaterThanOrEqual(p.confidence, 60)
    }
    func testIncomeWithAccountAndThousandsSeparator() throws {
        let p = try XCTUnwrap(parse("received salary 5,000 in HDFC Bank"))
        XCTAssertEqual(p.kind, .income); XCTAssertEqual(p.amount, 5000)
        XCTAssertEqual(p.categoryID, salary.id); XCTAssertEqual(p.accountID, bank.id)
        XCTAssertEqual(p.date, now)
    }
    func testTransferFromTo() throws {
        let p = try XCTUnwrap(parse("transfer 200 from HDFC Bank to Cash"))
        XCTAssertEqual(p.kind, .transfer); XCTAssertEqual(p.amount, 200)
        XCTAssertEqual(p.accountID, bank.id); XCTAssertEqual(p.destinationAccountID, cash.id)
        XCTAssertNil(p.categoryID); XCTAssertEqual(p.payee, "")
        let reversed = try XCTUnwrap(parse("moved 50 to HDFC Bank from Cash"))
        XCTAssertEqual(reversed.accountID, cash.id); XCTAssertEqual(reversed.destinationAccountID, bank.id)
    }
    func testLongestAccountNameWins() throws {
        XCTAssertEqual(try XCTUnwrap(parse("paid 10 for lunch from Cash Wallet")).accountID, wallet.id)
        XCTAssertEqual(try XCTUnwrap(parse("paid 10 for lunch from Cash")).accountID, cash.id)
    }
    func testAmountVariants() throws {
        XCTAssertEqual(parse("paid $45 for taxi")?.amount, 45)
        XCTAssertEqual(parse("rent 1,200.50")?.amount, dec("1200.50"))
        XCTAssertEqual(parse("bought laptop 2k")?.amount, 2000)
        XCTAssertEqual(parse("₹250 groceries")?.amount, 250)
        XCTAssertEqual(parse("spent 30 on lunch 3 days ago")?.amount, 30)
        XCTAssertEqual(parse("spent 30 on lunch on 5th march")?.amount, 30)
        XCTAssertEqual(parse("march 5 spent 30 on lunch")?.amount, 30)
        XCTAssertEqual(parse("2025-03-01 paid 80 rent")?.amount, 80)
        XCTAssertEqual(parse("saved 10% and spent 40 on gas")?.amount, 40)
    }
    func testRejectsInvalid() {
        XCTAssertNil(parse(""))
        XCTAssertNil(parse("bought some coffee"))
        XCTAssertNil(parse("paid 12.345 for lunch"))
        XCTAssertNil(parse("   "))
        XCTAssertNil(parse("on 5th march"))
    }
    func testDates() throws {
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee today")).date, now)
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee day before yesterday")).date, date(2025, 3, 10))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee 3 days ago")).date, date(2025, 3, 9))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee 2 weeks ago")).date, date(2025, 2, 26))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee last week")).date, date(2025, 3, 5))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee on monday")).date, date(2025, 3, 10))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee last wednesday")).date, date(2025, 3, 5))     // today is Wednesday
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee last friday")).date, date(2025, 3, 7))
        XCTAssertEqual(try XCTUnwrap(parse("spent 5 on coffee on 2025-02-28")).date, date(2025, 2, 28))
        XCTAssertEqual(try XCTUnwrap(parse("paid 1200 rent on 1 March")).date, date(2025, 3, 1))
        XCTAssertEqual(try XCTUnwrap(parse("paid 100 rent on december 25")).date, date(2024, 12, 25))      // future → previous year
        XCTAssertEqual(try XCTUnwrap(parse("paid 100 rent on 31 feb 2025")).date, now)                     // invalid date ignored
    }
    func testCategorySynonymsAndKindFiltering() throws {
        XCTAssertEqual(try XCTUnwrap(parse("uber 18")).categoryID, transport.id)
        XCTAssertEqual(try XCTUnwrap(parse("paid 900 rent")).categoryID, housing.id)
        XCTAssertEqual(try XCTUnwrap(parse("got a refund of 25")).categoryID, otherIncome.id)
        XCTAssertNil(try XCTUnwrap(parse("received 25 for coffee")).categoryID, "income must not take an expense category")
        XCTAssertEqual(try XCTUnwrap(parse("received 25 for coffee")).kind, .income)
    }
    func testPayeeExtraction() throws {
        XCTAssertEqual(try XCTUnwrap(parse("paid 40 to John Smith for dinner")).payee, "John Smith")
        XCTAssertEqual(try XCTUnwrap(parse("received 500 from Acme Corp")).payee, "Acme Corp")
        XCTAssertEqual(try XCTUnwrap(parse("spent 10 at Costco yesterday")).payee, "Costco")
        XCTAssertEqual(try XCTUnwrap(parse("spent 10 from HDFC Bank on lunch")).payee, "")          // account is not a payee
        XCtAssertEqualPayeeEmpty(try XCTUnwrap(parse("spent 10 on lunch at home")))                  // lower-case → not a proper noun
    }
    private func XCtAssertEqualPayeeEmpty(_ p: ParsedTransaction) { XCTAssertEqual(p.payee, "") }
    func testNoteKeepsOriginalText() throws {
        XCTAssertEqual(try XCTUnwrap(parse("  spent 5 on coffee  ")).note, "spent 5 on coffee")
    }
}

@MainActor
final class Phase3ServiceTests: XCTestCase {
    func testRecentAveragesUseCompleteMonths() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func d(_ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: 2025, month: m, day: day, hour: 12))! }
        let txs = [TransactionValue(kind: .income, amount: 3000, date: d(1, 5)), TransactionValue(kind: .expense, amount: 1000, date: d(1, 6)),
                   TransactionValue(kind: .income, amount: 3000, date: d(2, 5)), TransactionValue(kind: .expense, amount: 2000, date: d(2, 6)),
                   TransactionValue(kind: .income, amount: 9999, date: d(3, 5))]            // current month: ignored
        let a = IntelligenceService.recentAverages(txs, now: d(3, 15), calendar: cal)
        XCTAssertEqual(a.months, 2); XCTAssertEqual(a.income, 3000); XCTAssertEqual(a.expense, 1500)
        let only = IntelligenceService.recentAverages([TransactionValue(kind: .expense, amount: 40, date: d(3, 5))], now: d(3, 15), calendar: cal)
        XCTAssertEqual(only.months, 0); XCTAssertEqual(only.expense, 40)
        XCTAssertEqual(IntelligenceService.recentAverages([], now: d(3, 15), calendar: cal).months, 0)
    }

    func testReportOnRealisticData() throws {
        let store = try makeStore()
        let main = store.addAccount("Main", opening: 10_000)
        let food = try XCTUnwrap(store.category("Food & Dining")), salary = try XCTUnwrap(store.category("Salary"))
        let now = Date(), cal = Calendar.current
        for k in 1...3 {
            let m = cal.date(byAdding: .month, value: -k, to: now)!
            store.addTx(.income, "5000", account: main, category: salary, date: m)
            store.addTx(.expense, "3000", account: main, category: food, date: m)
        }
        let b = Budget(amount: 100); store.context.insert(b); b.category = food
        store.addTx(.expense, "150", account: main, category: food, date: now)
        try store.save()
        let r = try IntelligenceService.report(context: store.context, now: now, currencyCode: "USD")
        XCTAssertEqual(r.inputs.monthlyIncome, 5000); XCTAssertEqual(r.inputs.monthlyExpense, 3000)
        XCTAssertEqual(r.inputs.budgetsExceeded, 1)
        XCTAssertFalse(r.limitedData)
        XCTAssertTrue(r.insights.contains { $0.id.hasPrefix("budget-") && $0.severity == .warning })
        XCTAssertTrue((0...100).contains(r.health.score))
        XCTAssertGreaterThan(r.health.score, 40)
    }

    func testForecastServiceIncludesRecurringSubscriptionsAndEMIs() throws {
        let store = try makeStore()
        let main = store.addAccount("Main", opening: 1000)
        let now = Date(), cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        let r = RecurringTransaction(title: "Salary", kind: .income, amount: 2000, frequencyRaw: "monthly", startDate: tomorrow)
        store.context.insert(r); r.account = main
        let s = Subscription(name: "Netflix", amount: 15, billingCycleRaw: "weekly", nextBillingDate: tomorrow); store.context.insert(s); s.account = main
        _ = LoanService.create(name: "Car", lender: "", principal: 1200, annualRatePercent: 0, months: 12, firstDue: tomorrow, account: main, context: store.context)
        let card = store.addAccount("Visa", opening: -5000); card.type = .creditCard           // not liquid → excluded from start balance
        try store.save()
        let events = try IntelligenceService.scheduledEvents(context: store.context, now: now, days: 30)
        XCTAssertEqual(events.filter { $0.label == "Salary" }.count, 1)
        XCTAssertGreaterThanOrEqual(events.filter { $0.label == "Netflix" }.count, 4)
        XCTAssertEqual(events.filter { $0.label == "Car" }.count, 1)
        let f = try IntelligenceService.forecast(context: store.context, days: 30, now: now)
        XCTAssertEqual(f.points[0].balance, 1000)
        XCTAssertEqual(f.scheduledIn, 2000)
        XCTAssertGreaterThan(f.scheduledOut, 100)
        XCTAssertEqual(f.points.count, 31)
    }

    func testQuickAddEndToEndCreatesValidatedTransaction() throws {
        let store = try makeStore()
        let main = store.addAccount("Main"); try store.save()
        let vm = QuickAddViewModel(store: store)
        vm.text = "spent 12.50 on coffee at Starbucks"
        XCTAssertEqual(vm.parsed?.amount, Decimal(string: "12.50"))
        XCTAssertEqual(vm.categoryName, "Food & Dining")
        XCTAssertTrue(vm.save())
        let t = try XCTUnwrap(store.context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(t.amount, Decimal(string: "12.50")); XCTAssertEqual(t.kind, .expense)
        XCTAssertEqual(t.account?.id, main.id); XCTAssertEqual(t.payee, "Starbucks"); XCTAssertEqual(t.subcategory?.name, "Coffee")
        XCTAssertTrue(try IntegrityService.check(context: store.context).isEmpty)
        vm.text = "nothing here"
        XCTAssertNil(vm.parsed); XCTAssertFalse(vm.save())
    }
    func testQuickAddTransfer() throws {
        let store = try makeStore()
        store.addAccount("Bank", opening: 500); store.addAccount("Cash"); try store.save()
        let vm = QuickAddViewModel(store: store)
        vm.text = "transfer 100 from Bank to Cash"
        XCTAssertTrue(vm.save())
        let t = try XCTUnwrap(store.context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(t.kind, .transfer); XCTAssertEqual(t.account?.name, "Bank"); XCTAssertEqual(t.destinationAccount?.name, "Cash")
        XCTAssertTrue(try IntegrityService.check(context: store.context).isEmpty)
    }
    func testInvestmentsViewModel() throws {
        let store = try makeStore()
        store.context.insert(Asset(name: "Index Fund", typeRaw: "investment", currentValue: 1200, purchaseValue: 1000))
        store.context.insert(Asset(name: "House", typeRaw: "property", currentValue: 300_000, purchaseValue: 250_000))
        try store.save()
        let vm = InvestmentsViewModel(store: store); vm.reload()
        XCTAssertEqual(vm.summary.holdings.map(\.name), ["Index Fund"])
        XCTAssertEqual(vm.summary.gain, 200)
    }
}

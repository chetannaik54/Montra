import XCTest
@testable import Montra

final class Phase2CalculatorTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }

    // MARK: recurrence
    func testMonthlyAnchoredOnMonthEndDoesNotDrift() {
        let d = RecurrenceCalculator.occurrences(start: date(2025, 1, 31), frequency: .monthly, notBefore: date(2025, 1, 1), through: date(2025, 5, 31), calendar: cal)
        XCTAssertEqual(d, [date(2025, 1, 31), date(2025, 2, 28), date(2025, 3, 31), date(2025, 4, 30), date(2025, 5, 31)])
    }
    func testOccurrencesRespectNotBeforeEndDateAndLimit() {
        let start = date(2025, 1, 1)
        XCTAssertEqual(RecurrenceCalculator.occurrences(start: start, frequency: .weekly, notBefore: date(2025, 1, 10), through: date(2025, 1, 31), calendar: cal),
                       [date(2025, 1, 15), date(2025, 1, 22), date(2025, 1, 29)])
        XCTAssertEqual(RecurrenceCalculator.occurrences(start: start, frequency: .daily, notBefore: start, through: date(2025, 12, 31), endDate: date(2025, 1, 3), calendar: cal).count, 3)
        XCTAssertEqual(RecurrenceCalculator.occurrences(start: start, frequency: .daily, notBefore: start, through: date(2030, 1, 1), limit: 10, calendar: cal).count, 10)
    }
    func testNextAfter() {
        XCTAssertEqual(RecurrenceCalculator.next(start: date(2025, 1, 15), frequency: .monthly, after: date(2025, 1, 15), calendar: cal), date(2025, 2, 15))
        XCTAssertEqual(RecurrenceCalculator.next(start: date(2025, 1, 15), frequency: .yearly, after: date(2025, 6, 1), calendar: cal), date(2026, 1, 15))
        XCTAssertEqual(RecurrenceCalculator.next(start: date(2025, 1, 1), frequency: .biweekly, after: date(2025, 1, 1), calendar: cal), date(2025, 1, 15))
    }

    // MARK: loans
    func testEMIKnownValue() {
        XCTAssertEqual(LoanCalculator.emi(principal: 100_000, annualRatePercent: 12, months: 12), dec("8884.88"))
        XCTAssertEqual(LoanCalculator.emi(principal: 120_000, annualRatePercent: 0, months: 12), 10_000)
        XCTAssertEqual(LoanCalculator.emi(principal: 0, annualRatePercent: 10, months: 12), 0)
        XCTAssertEqual(LoanCalculator.emi(principal: 1000, annualRatePercent: 10, months: 0), 0)
    }
    func testScheduleClearsPrincipalExactly() {
        for (p, r, m) in [(Decimal(100_000), Decimal(12), 12), (Decimal(string: "250000.55")!, Decimal(string: "8.35")!, 60), (Decimal(1000), Decimal(0), 7), (Decimal(string: "999.99")!, Decimal(24), 3)] {
            let s = LoanCalculator.schedule(principal: p, annualRatePercent: r, months: m, firstDue: date(2025, 1, 31), calendar: cal)
            XCTAssertEqual(s.count, m)
            XCTAssertEqual(s.reduce(Decimal(0)) { $0 + $1.principal }, p, "principal must sum exactly for \(p)/\(r)/\(m)")
            XCTAssertEqual(s.last?.closingBalance, 0)
            XCTAssertTrue(s.allSatisfy { $0.payment == $0.principal + $0.interest })
            XCTAssertTrue(s.allSatisfy { $0.principal > 0 && $0.interest >= 0 })
        }
    }
    func testScheduleFirstRowAndDates() {
        let s = LoanCalculator.schedule(principal: 100_000, annualRatePercent: 12, months: 12, firstDue: date(2025, 1, 31), calendar: cal)
        XCTAssertEqual(s[0].interest, 1000)                      // 100000 × 1%
        XCTAssertEqual(s[0].principal, dec("7884.88"))
        XCTAssertEqual(s[1].dueDate, date(2025, 2, 28))
        XCTAssertEqual(s[2].dueDate, date(2025, 3, 31))
        XCTAssertEqual(LoanCalculator.totalInterest(s), s.reduce(0) { $0 + $1.interest })
        XCTAssertTrue(LoanCalculator.schedule(principal: -5, annualRatePercent: 5, months: 5, firstDue: Date()).isEmpty)
    }

    // MARK: cards
    func testUtilizationAndAvailable() {
        XCTAssertEqual(CreditCardCalculator.utilization(owed: 250, limit: 1000), dec("0.25"))
        XCTAssertEqual(CreditCardCalculator.utilization(owed: -50, limit: 1000), 0)
        XCTAssertEqual(CreditCardCalculator.utilization(owed: 1, limit: 0), 1)
        XCTAssertEqual(CreditCardCalculator.available(owed: 300, limit: 1000), 700)
        XCTAssertEqual(CreditCardCalculator.available(owed: 1200, limit: 1000), -200)
    }
    func testNextOccurrenceOfDay() {
        XCTAssertEqual(CreditCardCalculator.nextOccurrence(ofDay: 20, onOrAfter: date(2025, 3, 10), calendar: cal), date(2025, 3, 20, 0))
        XCTAssertEqual(CreditCardCalculator.nextOccurrence(ofDay: 20, onOrAfter: date(2025, 3, 20), calendar: cal), date(2025, 3, 20, 0))
        XCTAssertEqual(CreditCardCalculator.nextOccurrence(ofDay: 5, onOrAfter: date(2025, 3, 20), calendar: cal), date(2025, 4, 5, 0))
        XCTAssertEqual(CreditCardCalculator.nextOccurrence(ofDay: 31, onOrAfter: date(2025, 2, 10), calendar: cal), date(2025, 2, 28, 0))
        XCTAssertEqual(CreditCardCalculator.nextOccurrence(ofDay: 15, onOrAfter: date(2025, 12, 20), calendar: cal), date(2026, 1, 15, 0))
    }

    // MARK: subscriptions & goals
    func testSubscriptionEquivalents() {
        XCTAssertEqual(SubscriptionCalculator.monthlyEquivalent(amount: 10, cycle: .weekly), dec("43.33"))
        XCTAssertEqual(SubscriptionCalculator.monthlyEquivalent(amount: 120, cycle: .yearly), 10)
        XCTAssertEqual(SubscriptionCalculator.monthlyEquivalent(amount: 30, cycle: .quarterly), 10)
        XCTAssertEqual(SubscriptionCalculator.monthlyEquivalent(amount: dec("9.99"), cycle: .monthly), dec("9.99"))
        XCTAssertEqual(SubscriptionCalculator.annualCost(amount: dec("9.99"), cycle: .monthly), dec("119.88"))
        XCTAssertEqual(SubscriptionCalculator.annualCost(amount: 5, cycle: .weekly), 260)
    }
    func testGoalProgress() {
        let p = SavingsGoalCalculator.progress(target: 1000, saved: 250)
        XCTAssertEqual(p.fraction, dec("0.25")); XCTAssertEqual(p.remaining, 750); XCTAssertFalse(p.isComplete)
        let done = SavingsGoalCalculator.progress(target: 1000, saved: 1200)
        XCTAssertEqual(done.remaining, 0); XCTAssertTrue(done.isComplete); XCTAssertEqual(done.fraction, dec("1.2"))
        XCTAssertFalse(SavingsGoalCalculator.progress(target: 0, saved: 0).isComplete)
    }
    func testRequiredMonthlyRoundsUp() {
        XCTAssertEqual(SavingsGoalCalculator.requiredMonthly(remaining: 1000, now: date(2025, 1, 1), targetDate: date(2025, 4, 1), calendar: cal), dec("333.34"))
        XCTAssertEqual(SavingsGoalCalculator.requiredMonthly(remaining: 600, now: date(2025, 1, 1), targetDate: date(2025, 7, 1), calendar: cal), 100)
        XCTAssertEqual(SavingsGoalCalculator.requiredMonthly(remaining: 500, now: date(2025, 1, 1), targetDate: date(2025, 1, 10), calendar: cal), 500)   // < 1 month → 1
        XCTAssertNil(SavingsGoalCalculator.requiredMonthly(remaining: 500, now: date(2025, 2, 1), targetDate: date(2025, 1, 1), calendar: cal))
        XCTAssertEqual(SavingsGoalCalculator.requiredMonthly(remaining: 0, now: Date(), targetDate: Date().addingTimeInterval(1e7)), 0)
    }

    // MARK: net worth
    func testNetWorth() {
        let n = NetWorthCalculator.compute(accountBalances: [1000, dec("-250.50"), 500], assetValues: [10_000, 5_000],
                                           liabilityValues: [2_000], loanOutstanding: dec("3000.25"))
        XCTAssertEqual(n.totalAssets, 16_500)
        XCTAssertEqual(n.totalLiabilities, dec("5250.75"))
        XCTAssertEqual(n.net, dec("11249.25"))
        XCTAssertEqual(NetWorthCalculator.compute(accountBalances: [], assetValues: [], liabilityValues: [100], loanOutstanding: 0).net, -100)
    }

    // MARK: csv
    func testCSVEscaping() {
        XCTAssertEqual(CSVExporter.escape("plain"), "plain")
        XCTAssertEqual(CSVExporter.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSVExporter.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVExporter.escape("line1\nline2"), "\"line1\nline2\"")
        for evil in ["=SUM(A1)", "+1", "-1", "@cmd", "\tx"] { XCTAssertTrue(CSVExporter.escape(evil).hasPrefix("'"), evil) }
        XCTAssertEqual(CSVExporter.escape(""), "")
    }
    func testCSVDocument() {
        let row = ExportRow(date: date(2025, 3, 5), kind: "Expense", amount: dec("12.50"), account: "Main, Bank", destinationAccount: "",
                            category: "Food", subcategory: "", payee: "=HYPERLINK(\"x\")", note: "ünï ☕")
        let csv = CSVExporter.csv([row], calendar: cal)
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Date,Type,Amount,Account,To Account,Category,Subcategory,Payee,Note")
        XCTAssertEqual(lines[1], "2025-03-05,Expense,12.5,\"Main, Bank\",,Food,,\"'=HYPERLINK(\"\"x\"\")\",ünï ☕")
        XCTAssertTrue(csv.hasSuffix("\r\n"))
    }

    // MARK: reminders
    func testReminderPlanning() {
        let now = date(2025, 3, 1, 8)
        let a = UUID(), b = UUID(), c = UUID()
        let planned = ReminderPlanner.plan([
            .init(kind: .subscription, id: a, title: "Netflix", amount: dec("9.99"), dueDate: date(2025, 3, 10), leadDays: 2),
            .init(kind: .emi, id: b, title: "Car", amount: 500, dueDate: date(2025, 3, 2), leadDays: 2),   // fire date already past
            .init(kind: .creditCardDue, id: c, title: "Visa", amount: nil, dueDate: date(2025, 3, 5), leadDays: 0)
        ], now: now, currencyCode: "USD", calendar: cal)
        XCTAssertEqual(planned.map(\.title), ["Visa", "Netflix"])
        XCTAssertEqual(planned[0].fireDate, date(2025, 3, 5, 9))
        XCTAssertEqual(planned[1].fireDate, date(2025, 3, 8, 9))
        XCTAssertTrue(planned[1].body.contains("renews in 2 days"))
        XCTAssertTrue(planned[0].body.contains("today"))
        XCTAssertTrue(planned.allSatisfy { $0.identifier.hasPrefix(ReminderPlanner.identifierPrefix) })
        XCTAssertEqual(Set(planned.map(\.identifier)).count, planned.count)
    }
    func testReminderCapAndOrdering() {
        let now = date(2025, 1, 1)
        let sources = (1...100).map { ReminderSource(kind: .recurring, id: UUID(), title: "R\($0)", amount: 1, dueDate: date(2025, 2, 1).addingTimeInterval(Double(100 - $0) * 86_400), leadDays: 0) }
        let planned = ReminderPlanner.plan(sources, now: now, currencyCode: "USD", calendar: cal)
        XCTAssertEqual(planned.count, ReminderPlanner.maxPending)
        XCTAssertEqual(planned.map(\.fireDate), planned.map(\.fireDate).sorted())
    }
}

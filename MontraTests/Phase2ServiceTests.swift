import XCTest
import SwiftData
import PDFKit
@testable import Montra

@MainActor
final class Phase2ServiceTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }

    func balance(_ store: MontraStore, _ a: Account) throws -> Decimal {
        FinanceCalculator.balance(accountID: a.id, opening: a.openingBalance, transactions: try store.context.fetch(FetchDescriptor<Transaction>()).map(\.value))
    }

    // MARK: recurring
    func testRecurringCatchUpIsCompleteAndIdempotent() throws {
        let store = try makeStore()
        let a = store.addAccount("Main", opening: 1000)
        let r = RecurringTransaction(title: "Rent", kind: .expense, amount: 300, frequencyRaw: "monthly", startDate: date(2025, 1, 31))
        store.context.insert(r); r.account = a
        try store.save()
        XCTAssertEqual(try RecurringService.processDue(context: store.context, now: date(2025, 4, 30), calendar: cal), 4)
        XCTAssertEqual(try RecurringService.processDue(context: store.context, now: date(2025, 4, 30), calendar: cal), 0)   // idempotent
        XCTAssertEqual(store.count(Transaction.self), 4)
        XCTAssertEqual(try balance(store, a), 1000 - 1200)
        XCTAssertEqual(r.nextDueDate, date(2025, 5, 31))
        XCTAssertEqual(try RecurringService.processDue(context: store.context, now: date(2025, 5, 31), calendar: cal), 1)
    }
    func testRecurringStopsAtEndDateAndSkipsPausedOrAccountless() throws {
        let store = try makeStore()
        let a = store.addAccount("Main")
        let ended = RecurringTransaction(title: "Gym", kind: .expense, amount: 10, frequencyRaw: "monthly", startDate: date(2025, 1, 1))
        ended.endDate = date(2025, 2, 15)
        let paused = RecurringTransaction(title: "Paused", kind: .income, amount: 10, frequencyRaw: "monthly", startDate: date(2025, 1, 1))
        paused.isActive = false
        let orphan = RecurringTransaction(title: "NoAccount", kind: .income, amount: 10, frequencyRaw: "monthly", startDate: date(2025, 1, 1))
        for r in [ended, paused, orphan] { store.context.insert(r) }
        ended.account = a; paused.account = a
        try store.save()
        XCTAssertEqual(try RecurringService.processDue(context: store.context, now: date(2025, 6, 1), calendar: cal), 2)   // Jan 1, Feb 1 only
        XCTAssertFalse(ended.isActive)
    }
    func testRecurringIncomeRaisesBalance() throws {
        let store = try makeStore()
        let a = store.addAccount("Main")
        let r = RecurringTransaction(title: "Salary", kind: .income, amount: dec("2500.75"), frequencyRaw: "weekly", startDate: date(2025, 1, 1))
        store.context.insert(r); r.account = a
        try store.save()
        _ = try RecurringService.processDue(context: store.context, now: date(2025, 1, 15), calendar: cal)
        XCTAssertEqual(try balance(store, a), dec("7502.25"))     // 3 payments
    }

    // MARK: loans
    func testLoanCreationAndPaymentFlow() throws {
        let store = try makeStore()
        let a = store.addAccount("Main", opening: 20_000)
        let loan = LoanService.create(name: "Car", lender: "Bank", principal: 100_000, annualRatePercent: 12, months: 12,
                                      firstDue: date(2025, 1, 31), account: a, context: store.context, calendar: cal)
        try store.save()
        XCTAssertEqual(loan.emis.count, 12)
        XCTAssertEqual(LoanService.outstandingPrincipal(loan), 100_000)
        let first = try XCTUnwrap(loan.emis.min { $0.installmentNumber < $1.installmentNumber })
        LoanService.markPaid(first, from: a, context: store.context)
        try store.save()
        XCTAssertTrue(first.isPaid)
        XCTAssertEqual(try balance(store, a), 20_000 - dec("8884.88"))
        XCTAssertEqual(LoanService.outstandingPrincipal(loan), 100_000 - first.principalComponent)
        LoanService.markPaid(first, from: a, context: store.context)          // double-pay guarded
        try store.save()
        XCTAssertEqual(store.count(Transaction.self), 1)
        try LoanService.undoPaid(first, context: store.context)
        try store.save()
        XCTAssertEqual(store.count(Transaction.self), 0)
        XCTAssertEqual(try balance(store, a), 20_000)
        XCTAssertFalse(first.isPaid)
    }
    func testLoanClosesWhenAllPaidAndCascadeDelete() throws {
        let store = try makeStore()
        let a = store.addAccount("Main", opening: 100_000)
        let loan = LoanService.create(name: "Small", lender: "", principal: 3000, annualRatePercent: 0, months: 3,
                                      firstDue: date(2025, 1, 1), account: a, context: store.context, calendar: cal)
        for e in loan.emis { LoanService.markPaid(e, from: a, context: store.context) }
        try store.save()
        XCTAssertTrue(loan.isClosed)
        XCTAssertEqual(LoanService.outstandingPrincipal(loan), 0)
        store.context.delete(loan); try store.save()
        XCTAssertEqual(store.count(EMI.self), 0)
        XCTAssertEqual(store.count(Transaction.self), 3)      // history of payments is kept
    }

    // MARK: subscriptions
    func testSubscriptionMarkPaidCreatesExpenseAndAdvances() throws {
        let store = try makeStore()
        let a = store.addAccount("Main", opening: 100)
        let s = Subscription(name: "Netflix", amount: dec("15.49"), billingCycleRaw: "monthly", nextBillingDate: date(2025, 1, 31))
        store.context.insert(s); s.account = a
        SubscriptionService.markPaid(s, context: store.context, on: date(2025, 1, 31), calendar: cal)
        try store.save()
        XCTAssertEqual(s.nextBillingDate, date(2025, 2, 28))
        XCTAssertEqual(try balance(store, a), dec("84.51"))
        let noAccount = Subscription(name: "X", amount: 5, billingCycleRaw: "weekly", nextBillingDate: date(2025, 1, 1))
        store.context.insert(noAccount)
        SubscriptionService.markPaid(noAccount, context: store.context, calendar: cal)
        XCTAssertEqual(noAccount.nextBillingDate, date(2025, 1, 8))
        XCTAssertEqual(store.count(Transaction.self), 1)
    }

    // MARK: reminders (fake notification center)
    final class FakeCenter: NotificationCentering {
        var granted = true; var replaced: [PlannedReminder] = []; var removed = 0
        func authorizationGranted() async -> Bool { granted }
        func requestAuthorization() async -> Bool { granted }
        func replaceAll(with reminders: [PlannedReminder]) async { replaced = reminders }
        func removeAll() async { removed += 1 }
    }
    func testReminderServiceSchedulesFromDatabase() async throws {
        let store = try makeStore()
        let now = Date()
        let s = Subscription(name: "Spotify", amount: 10, billingCycleRaw: "monthly", nextBillingDate: now.addingTimeInterval(10 * 86_400), reminderDaysBefore: 2)
        store.context.insert(s)
        let loan = LoanService.create(name: "Loan", lender: "", principal: 1200, annualRatePercent: 0, months: 12,
                                      firstDue: now.addingTimeInterval(20 * 86_400), account: nil, context: store.context)
        _ = loan
        let card = CreditCard(name: "Visa", creditLimit: 1000, statementDay: 1, dueDay: 15); store.context.insert(card)
        try store.save()
        let fake = FakeCenter()
        let n = await ReminderService(center: fake).refresh(store: store, now: now)
        XCTAssertEqual(n, 3)
        XCTAssertEqual(Set(fake.replaced.map(\.title)), ["Spotify", "Loan", "Visa"])
        fake.granted = false; fake.replaced = []
        let none = await ReminderService(center: fake).refresh(store: store, now: now)
        XCTAssertEqual(none, 0); XCTAssertTrue(fake.replaced.isEmpty); XCTAssertGreaterThan(fake.removed, 0)
    }

    // MARK: export
    func testExportRowsFilterByIntervalAndWriteFiles() throws {
        let store = try makeStore()
        let a = store.addAccount("Main"), b = store.addAccount("Savings")
        store.addTx(.expense, "10", account: a, category: store.category("Food & Dining"), date: date(2025, 1, 15))
        store.addTx(.income, "50", account: a, date: date(2025, 2, 15))
        store.addTx(.transfer, "5", account: a, to: b, date: date(2025, 2, 20))
        try store.save()
        let feb = DateInterval(start: date(2025, 2, 1), end: date(2025, 3, 1))
        let rows = try ExportService.rows(context: store.context, interval: feb)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(try ExportService.rows(context: store.context, interval: nil).count, 3)
        XCTAssertEqual(rows.first { $0.kind == "Transfer" }?.destinationAccount, "Savings")

        let csvURL = try ExportService.writeCSV(context: store.context, range: .all)
        let text = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("Date,Type,Amount"))
        XCTAssertEqual(text.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count, 4)
        let pdfURL = try ExportService.writePDF(context: store.context, range: .all, currencyCode: "USD")
        let pdf = try XCTUnwrap(PDFDocument(url: pdfURL))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 1)
        XCTAssertTrue((pdf.string ?? "").contains("Montra Report"))
    }
    func testPDFPaginatesLargeReports() {
        let rows = (0..<300).map { ExportRow(date: Date(), kind: "Expense", amount: 1, account: "A", destinationAccount: "", category: "C", subcategory: "", payee: "P\($0)", note: "") }
        let data = PDFReportGenerator.make(PDFReportInput(title: "T", periodText: "P", currencyCode: "USD", income: 0, expense: 300, categories: [("C", 300)], transactions: rows))
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "%PDF")
        XCTAssertGreaterThan(PDFDocument(data: data)?.pageCount ?? 0, 3)
    }
    func testExportRangeIntervals() {
        let now = date(2025, 3, 15)
        XCTAssertEqual(ExportRange.thisMonth.interval(now: now, calendar: cal)?.start, cal.date(from: DateComponents(year: 2025, month: 3, day: 1)))
        XCTAssertEqual(ExportRange.lastMonth.interval(now: now, calendar: cal)?.start, cal.date(from: DateComponents(year: 2025, month: 2, day: 1)))
        XCTAssertEqual(ExportRange.last3Months.interval(now: now, calendar: cal)?.start, cal.date(from: DateComponents(year: 2025, month: 1, day: 1)))
        XCTAssertNil(ExportRange.all.interval(now: now, calendar: cal))
    }

    // MARK: backup v2
    func testBackupRoundTripIncludesPhase2() throws {
        BackupService.rounds = 1_000; defer { BackupService.rounds = 200_000 }
        let src = try makeStore()
        let a = src.addAccount("Main", opening: 500)
        let r = RecurringTransaction(title: "Rent", kind: .expense, amount: 300, frequencyRaw: "monthly", startDate: date(2025, 1, 1))
        src.context.insert(r); r.account = a
        _ = try RecurringService.processDue(context: src.context, now: date(2025, 2, 5), calendar: cal)
        let sub = Subscription(name: "Netflix", amount: dec("9.99"), billingCycleRaw: "monthly", nextBillingDate: date(2025, 3, 1)); src.context.insert(sub); sub.account = a
        let loan = LoanService.create(name: "Car", lender: "B", principal: 1000, annualRatePercent: 10, months: 6, firstDue: date(2025, 2, 1), account: a, context: src.context, calendar: cal)
        LoanService.markPaid(try XCTUnwrap(loan.emis.min { $0.installmentNumber < $1.installmentNumber }), from: a, context: src.context)
        let card = CreditCard(name: "Visa", creditLimit: 5000, statementDay: 3, dueDay: 25, annualInterestRate: dec("19.99")); src.context.insert(card)
        let goal = SavingsGoal(name: "Trip", targetAmount: 2000, savedAmount: dec("350.25"), targetDate: date(2026, 1, 1)); src.context.insert(goal)
        src.context.insert(Asset(name: "Fund", typeRaw: "investment", currentValue: dec("1500.50"), purchaseValue: 1000))
        src.context.insert(Liability(name: "Family loan", typeRaw: "other", outstandingAmount: 400, annualInterestRate: 0))
        try src.save()

        let data = try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "correct horse")
        let dst = try makeStore()
        try BackupService.restore(data, passphrase: "correct horse", context: dst.context)
        try dst.save()

        XCTAssertEqual(dst.count(RecurringTransaction.self), 1)
        XCTAssertEqual(dst.count(Subscription.self), 1)
        XCTAssertEqual(dst.count(Loan.self), 1)
        XCTAssertEqual(dst.count(EMI.self), 6)
        XCTAssertEqual(dst.count(CreditCard.self), 1)
        XCTAssertEqual(dst.count(SavingsGoal.self), 1)
        XCTAssertEqual(dst.count(Asset.self), 1)
        XCTAssertEqual(dst.count(Liability.self), 1)
        XCTAssertEqual(dst.count(Transaction.self), src.count(Transaction.self))
        let l = try XCTUnwrap(dst.context.fetch(FetchDescriptor<Loan>()).first)
        XCTAssertEqual(l.emis.filter(\.isPaid).count, 1)
        XCTAssertNotNil(l.emis.first { $0.isPaid }?.paymentTransactionID)
        XCTAssertEqual(l.account?.name, "Main")
        XCTAssertEqual(try dst.context.fetch(FetchDescriptor<SavingsGoal>()).first?.savedAmount, dec("350.25"))
        XCTAssertEqual(try dst.context.fetch(FetchDescriptor<CreditCard>()).first?.annualInterestRate, dec("19.99"))
        let generated = try dst.context.fetch(FetchDescriptor<Transaction>()).filter { $0.recurringSource != nil }
        XCTAssertEqual(generated.count, 2)
        // restored recurring must not re-post what already exists
        XCTAssertEqual(try RecurringService.processDue(context: dst.context, now: date(2025, 2, 5), calendar: cal), 0)
        XCTAssertTrue(try IntegrityService.check(context: dst.context).isEmpty)
    }
    func testFormatV1BackupStillRestores() throws {
        BackupService.rounds = 1_000; defer { BackupService.rounds = 200_000 }
        let src = try makeStore(); src.addAccount("Old"); try src.save()
        var p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.formatVersion = 1
        p.recurring = nil; p.subscriptions = nil; p.loans = nil; p.creditCards = nil; p.savingsGoals = nil; p.assets = nil; p.liabilities = nil
        let data = try BackupService.encrypt(p, passphrase: "correct horse")
        let dst = try makeStore()
        try BackupService.restore(data, passphrase: "correct horse", context: dst.context)
        XCTAssertEqual(dst.count(Account.self), 1)
    }
    func testBackupRejectsDanglingPhase2References() throws {
        BackupService.rounds = 1_000; defer { BackupService.rounds = 200_000 }
        let src = try makeStore(); let a = src.addAccount("A")
        let s = Subscription(name: "S", amount: 5, billingCycleRaw: "monthly", nextBillingDate: Date()); src.context.insert(s); s.account = a
        try src.save()
        var p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.subscriptions?[0].accountID = UUID()
        XCTAssertThrowsError(try BackupService.validate(p))
        p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.loans = [LoanDTO(id: UUID(), name: "x", lender: "", principal: "-5", annualInterestRate: "1", tenureMonths: 1, startDate: Date(), isClosed: false, accountID: nil, emis: [])]
        XCTAssertThrowsError(try BackupService.validate(p))
    }
    func testEraseAllClearsPhase2Entities() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        _ = LoanService.create(name: "L", lender: "", principal: 100, annualRatePercent: 0, months: 2, firstDue: Date(), account: a, context: store.context)
        store.context.insert(Asset(name: "As", currentValue: 5)); store.context.insert(Liability(name: "Li", outstandingAmount: 5))
        store.context.insert(SavingsGoal(name: "G", targetAmount: 5)); store.context.insert(CreditCard(name: "C", creditLimit: 5))
        try store.save()
        try store.eraseAll()
        for n in [store.count(Loan.self), store.count(EMI.self), store.count(Asset.self), store.count(Liability.self), store.count(SavingsGoal.self), store.count(CreditCard.self), store.count(Account.self)] { XCTAssertEqual(n, 0) }
    }
}

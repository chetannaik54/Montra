import XCTest
import SwiftData
@testable import Montra

final class BankSMSParserTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    lazy var now = cal.date(from: DateComponents(year: 2025, month: 12, day: 5, hour: 15))!
    func parse(_ s: String) -> ParsedBankSMS? { BankSMSParser.parse(s, now: now, calendar: cal) }

    func testHDFCUPIDebit() throws {
        let p = try XCTUnwrap(parse("Sent Rs.500.00 From HDFC Bank A/C *1234 To SWIGGY On 01/12/25 Ref 534012345678 Not You? Call 18002586161/SMS BLOCK UPI to 7308080808"))
        XCTAssertEqual(p.kind, .expense); XCTAssertEqual(p.amount, dec("500.00")); XCTAssertEqual(p.accountLast4, "1234")
        XCTAssertEqual(p.merchant, "Swiggy"); XCTAssertEqual(p.date, date(2025, 12, 1)); XCTAssertEqual(p.reference, "534012345678")
        XCTAssertGreaterThanOrEqual(p.confidence, 80)
    }
    func testSBITransfer() throws {
        let p = try XCTUnwrap(parse("Dear Customer, your A/c X1234 is debited by Rs.2,000.00 on 02Dec25 trf to RAHUL SHARMA Ref No 123456789012. If not you, call 1800112211"))
        XCTAssertEqual(p.kind, .expense); XCTAssertEqual(p.amount, 2000); XCTAssertEqual(p.accountLast4, "1234")
        XCTAssertEqual(p.merchant, "Rahul Sharma"); XCTAssertEqual(p.date, date(2025, 12, 2))
    }
    func testICICICardSpendIgnoresAvailableLimit() throws {
        let p = try XCTUnwrap(parse("ICICI Bank Card XX9012 spent INR 3,499.00 on 03-Dec-25 at AMAZON PAY. Avl Lmt INR 96,501.00."))
        XCTAssertEqual(p.kind, .expense); XCTAssertEqual(p.amount, dec("3499.00")); XCTAssertEqual(p.accountLast4, "9012")
        XCTAssertEqual(p.merchant, "Amazon Pay"); XCTAssertEqual(p.date, date(2025, 12, 3))
    }
    func testCreditUsesFromNotBy() throws {
        let p = try XCTUnwrap(parse("Dear Customer, INR 25,000.00 credited to your A/c XX1234 on 01-12-2025 by NEFT from ACME CORP. Avl Bal INR 70,000.50"))
        XCTAssertEqual(p.kind, .income); XCTAssertEqual(p.amount, 25000); XCTAssertEqual(p.merchant, "Acme Corp")
        XCTAssertEqual(p.balanceAfter, dec("70000.50")); XCTAssertEqual(p.date, date(2025, 12, 1)); XCTAssertEqual(p.accountLast4, "1234")
    }
    func testUPIDebitCreditPicksDebitFirstAndVPAMerchant() throws {
        let p = try XCTUnwrap(parse("Rs 150.00 debited from A/c XX1234 on 04-12-25 and credited to VPA chaiwala@oksbi (UPI Ref 987654321012)"))
        XCTAssertEqual(p.kind, .expense); XCTAssertEqual(p.merchant, "chaiwala"); XCTAssertEqual(p.reference, "987654321012")
    }
    func testAmountVariants() throws {
        XCTAssertEqual(parse("A/c XX1234 debited by 450.00 on 01-12-25 at ZOMATO")?.amount, 450)
        XCTAssertEqual(parse("Rs 1,25,000.00 credited to A/c XX1234 on 01-12-25")?.amount, 125000)
        XCTAssertEqual(parse("₹899.00 spent on your Card ending 4321 at NETFLIX on 02/12/2025")?.amount, 899)
        let n = try XCTUnwrap(parse("₹899.00 spent on your Card ending 4321 at NETFLIX on 02/12/2025"))
        XCTAssertEqual(n.accountLast4, "4321"); XCTAssertEqual(n.merchant, "Netflix"); XCTAssertEqual(n.date, date(2025, 12, 2))
        XCTAssertEqual(parse("Rs.0.50 debited from A/c XX1234 at TEST")?.amount, dec("0.50"))
    }
    func testBalanceIsNeverTheAmount() throws {
        let p = try XCTUnwrap(parse("A/c XX1234 Avl Bal Rs 9,999.00. Rs 75.00 debited at STORE on 01-12-25"))
        XCTAssertEqual(p.amount, 75)
    }
    func testOptionalPartsMissing() throws {
        let p = try XCTUnwrap(parse("Rs 100 debited from your account at STORE"))
        XCTAssertNil(p.date); XCTAssertNil(p.accountLast4); XCTAssertEqual(p.merchant, "Store")
        let c = try XCTUnwrap(parse("Rs 500 credited to your A/c XX1234"))
        XCTAssertEqual(c.merchant, ""); XCTAssertEqual(c.kind, .income)
    }
    func testDateWithoutYearNeverLandsInTheFuture() throws {
        XCTAssertEqual(try XCTUnwrap(parse("Rs 10 debited from A/c XX1234 on 25-Dec at SHOP")).date, date(2024, 12, 25))
        XCTAssertEqual(try XCTUnwrap(parse("Rs 10 debited from A/c XX1234 on 02-Dec at SHOP")).date, date(2025, 12, 2))
        XCTAssertNil(try XCTUnwrap(parse("Rs 10 debited from A/c XX1234 on 31-02-25 at SHOP")).date)   // invalid calendar date
    }
    func testTodayKeepsExactTime() throws {
        XCTAssertEqual(try XCTUnwrap(parse("Rs 10 debited from A/c XX1234 on 05-12-25 at SHOP")).date, now)
    }
    func testOTPAndNonTransactionsRejected() {
        for s in ["123456 is your OTP for transaction of Rs 500.00 at AMAZON. Do not share with anyone.",
                  "Your OTP for payment of Rs 1,000 is 456789. Valid for 10 minutes.",
                  "Pre-approved personal loan offer of Rs 5,00,000! Apply now at bank.com",
                  "Your credit card bill of Rs 12,000 is due on 10-12-25. Pay now to avoid charges.",
                  "Your a/c XX1234 Avl Bal is Rs 5,000.00",
                  "Transaction of Rs 500 at AMAZON failed due to insufficient balance.",
                  "Hi, lunch tomorrow?", "", "short"] {
            XCTAssertNil(parse(s), "should reject: \(s)")
        }
    }
    func testOTPFooterDoesNotBlockRealAlert() {
        XCTAssertNotNil(parse("Rs 500 debited from A/c XX1234 on 01-12-25 at SWIGGY. Never share OTP/CVV with anyone."))
    }
}

@MainActor
final class SMSImportServiceTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    lazy var now = cal.date(from: DateComponents(year: 2025, month: 12, day: 5, hour: 15))!
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }
    let hdfc = "Sent Rs.500.00 From HDFC Bank A/C *1234 To SWIGGY On 01/12/25 Ref 534012345678 Not You? Call 18002586161"

    func setup() throws -> (MontraStore, Account) {
        let store = try makeStore()
        let a = store.addAccount("HDFC", opening: 1000); a.last4 = "1234"
        try store.save()
        return (store, a)
    }
    func process(_ s: String, _ store: MontraStore) throws -> SMSImportOutcome { try SMSImportService.process(s, store: store, now: now, calendar: cal) }
    func balance(_ store: MontraStore, _ a: Account) throws -> Decimal {
        FinanceCalculator.balance(accountID: a.id, opening: a.openingBalance, transactions: try store.context.fetch(FetchDescriptor<Transaction>()).map(\.value))
    }

    func testConfidentMessageImportsAutomatically() throws {
        let (store, a) = try setup()
        guard case .imported(let msg) = try process(hdfc, store) else { return XCTFail("expected import") }
        XCTAssertTrue(msg.contains("HDFC")); XCTAssertTrue(msg.contains("Swiggy"))
        let t = try XCTUnwrap(store.context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(t.amount, 500); XCTAssertEqual(t.kind, .expense); XCTAssertEqual(t.payee, "Swiggy")
        XCTAssertEqual(t.category?.name, "Food & Dining"); XCTAssertEqual(t.note, "SMS import")
        XCTAssertEqual(t.date, cal.date(from: DateComponents(year: 2025, month: 12, day: 1, hour: 12)))
        XCTAssertEqual(try balance(store, a), 500)
        let rec = try XCTUnwrap(store.context.fetch(FetchDescriptor<SMSImport>()).first)
        XCTAssertEqual(rec.status, .imported); XCTAssertEqual(rec.rawText, "", "raw SMS must not be kept"); XCTAssertEqual(rec.transactionID, t.id)
        XCTAssertTrue(try IntegrityService.check(context: store.context).isEmpty)
    }
    func testSameMessageNeverImportedTwice() throws {
        let (store, _) = try setup()
        _ = try process(hdfc, store)
        XCTAssertEqual(try process(hdfc, store), .duplicate)
        XCTAssertEqual(try process("  " + hdfc.uppercased().replacingOccurrences(of: " ", with: "   ") + "\n", store), .duplicate)
        XCTAssertEqual(store.count(Transaction.self), 1); XCTAssertEqual(store.count(SMSImport.self), 1)
    }
    func testCreditIncreasesBalance() throws {
        let (store, a) = try setup()
        _ = try process("Dear Customer, INR 25,000.00 credited to your A/c XX1234 on 01-12-2025 by NEFT from ACME CORP. Avl Bal INR 70,000.50", store)
        XCTAssertEqual(try balance(store, a), 26_000)
        XCTAssertEqual(try store.context.fetch(FetchDescriptor<Transaction>()).first?.kind, .income)
    }
    func testUnknownAccountGoesToReviewThenApproveCreatesTransaction() throws {
        let (store, a) = try setup()
        let sms = hdfc.replacingOccurrences(of: "*1234", with: "*9999")
        guard case .needsReview(let msg) = try process(sms, store) else { return XCTFail("expected review") }
        XCTAssertTrue(msg.contains("9999"))
        XCTAssertEqual(store.count(Transaction.self), 0)
        let item = try XCTUnwrap(store.context.fetch(FetchDescriptor<SMSImport>()).first)
        XCTAssertEqual(item.status, .pending); XCTAssertFalse(item.rawText.isEmpty)
        XCTAssertEqual(SMSImportService.pendingCount(context: store.context), 1)
        try SMSImportService.approve(item, accountID: a.id, categoryID: store.category("Food & Dining")?.id, subcategoryID: nil, store: store)
        XCTAssertEqual(store.count(Transaction.self), 1); XCTAssertEqual(item.status, .imported); XCTAssertEqual(item.rawText, "")
        XCTAssertEqual(SMSImportService.pendingCount(context: store.context), 0)
        XCTAssertEqual(try balance(store, a), 500)
        XCTAssertEqual(try process(sms, store), .duplicate)         // still deduplicated after approval
    }
    func testApproveRejectsWrongCategoryKindAndMissingAccount() throws {
        let (store, a) = try setup()
        _ = try process(hdfc.replacingOccurrences(of: "*1234", with: "*9999"), store)
        let item = try XCTUnwrap(store.context.fetch(FetchDescriptor<SMSImport>()).first)
        XCTAssertThrowsError(try SMSImportService.approve(item, accountID: a.id, categoryID: store.category("Salary")?.id, subcategoryID: nil, store: store))
        XCTAssertThrowsError(try SMSImportService.approve(item, accountID: UUID(), categoryID: nil, subcategoryID: nil, store: store))
        XCTAssertEqual(item.status, .pending); XCTAssertEqual(store.count(Transaction.self), 0)
    }
    func testDismissErasesTextButKeepsDedup() throws {
        let (store, _) = try setup()
        let sms = hdfc.replacingOccurrences(of: "*1234", with: "*9999")
        _ = try process(sms, store)
        let item = try XCTUnwrap(store.context.fetch(FetchDescriptor<SMSImport>()).first)
        try SMSImportService.dismiss(item, store: store)
        XCTAssertEqual(item.status, .dismissed); XCTAssertEqual(item.rawText, "")
        XCTAssertEqual(try process(sms, store), .duplicate)
    }
    func testAutoImportOffSendsEverythingToReview() throws {
        let (store, _) = try setup()
        store.settings().autoImportSMS = false; try store.save()
        guard case .needsReview(let m) = try process(hdfc, store) else { return XCTFail() }
        XCTAssertTrue(m.contains("auto-import is off")); XCTAssertEqual(store.count(Transaction.self), 0)
    }
    func testPossibleDuplicateOfManualEntryIsHeldForReview() throws {
        let (store, a) = try setup()
        store.addTx(.expense, "500", account: a, date: cal.date(from: DateComponents(year: 2025, month: 12, day: 1, hour: 20))!)
        try store.save()
        guard case .needsReview(let m) = try process(hdfc, store) else { return XCTFail("expected review") }
        XCTAssertTrue(m.contains("already have"))
        XCTAssertEqual(store.count(Transaction.self), 1)
    }
    func testAmbiguousAccountsGoToReview() throws {
        let (store, _) = try setup()
        let b = store.addAccount("Other HDFC"); b.last4 = "1234"; try store.save()
        guard case .needsReview = try process(hdfc, store) else { return XCTFail("two accounts share the digits") }
    }
    func testArchivedAccountsAreNotMatched() throws {
        let (store, a) = try setup()
        a.isArchived = true; try store.save()
        guard case .needsReview = try process(hdfc, store) else { return XCTFail() }
    }
    func testNonTransactionIsIgnoredAndLeavesNoTrace() throws {
        let (store, _) = try setup()
        guard case .ignored = try process("Your OTP is 123456 for login. Do not share.", store) else { return XCTFail() }
        XCTAssertEqual(store.count(SMSImport.self), 0); XCTAssertEqual(store.count(Transaction.self), 0)
    }
    func testPayeeMemoryOverridesKeywordCategory() throws {
        let (store, a) = try setup()
        store.addTx(.expense, "30", account: a, category: store.category("Entertainment"), date: cal.date(from: DateComponents(year: 2025, month: 11, day: 1, hour: 12))!).payee = "Swiggy"
        try store.save()
        _ = try process(hdfc, store)
        let imported = try store.context.fetch(FetchDescriptor<Transaction>()).first { $0.note == "SMS import" }
        XCTAssertEqual(imported?.category?.name, "Entertainment")
    }

    // MARK: outbox & intent
    func testOutboxHoldsMessagesUntilDrained() throws {
        let (store, a) = try setup()
        let dir = FileManager.default.temporaryDirectory.appending(path: "outbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try SMSOutbox.enqueue(hdfc, now: now, directory: dir)
        try SMSOutbox.enqueue("garbage not a bank message", now: now, directory: dir)
        XCTAssertEqual(SMSOutbox.pendingFiles(directory: dir).count, 2)
        XCTAssertEqual(SMSOutbox.drain(store: store, directory: dir), 2)
        XCTAssertTrue(SMSOutbox.pendingFiles(directory: dir).isEmpty)
        XCTAssertEqual(store.count(Transaction.self), 1)
        XCTAssertEqual(try balance(store, a), 500)
        XCTAssertEqual(SMSOutbox.drain(store: store, directory: dir), 0)
    }
    func testIntentImportsThroughSharedStore() async throws {
        let (store, a) = try setup()
        MontraRuntime.override = { store }
        defer { MontraRuntime.override = nil }
        var intent = ImportSMSIntent()
        intent.message = hdfc
        _ = try await intent.perform()
        XCTAssertEqual(try balance(store, a), 1000 - 500)
        _ = try await intent.perform()                                   // running twice must not double-import
        XCTAssertEqual(store.count(Transaction.self), 1)
    }
    func testIntentFallsBackToOutboxWhenStoreUnavailable() async throws {
        struct Locked: Error {}
        MontraRuntime.override = { throw Locked() }
        let before = SMSOutbox.pendingFiles().count
        defer {
            MontraRuntime.override = nil
            SMSOutbox.pendingFiles().forEach { try? FileManager.default.removeItem(at: $0) }
        }
        var intent = ImportSMSIntent()
        intent.message = hdfc
        _ = try await intent.perform()
        XCTAssertEqual(SMSOutbox.pendingFiles().count, before + 1)
    }

    // MARK: account form, backup, erase, view model
    func testAccountLast4Validation() throws {
        let store = try makeStore()
        let vm = AccountFormViewModel(store: store)
        vm.name = "A"
        for bad in ["12", "12ab", "12345", "x234"] { vm.last4 = bad; XCTAssertFalse(vm.save(), bad) }
        vm.last4 = "1234"; XCTAssertTrue(vm.save())
        XCTAssertEqual(try store.context.fetch(FetchDescriptor<Account>()).first?.last4, "1234")
        let blank = AccountFormViewModel(store: store); blank.name = "B"; blank.last4 = ""
        XCTAssertTrue(blank.save())
    }
    func testBackupKeepsLast4AndDeduplicationLedger() throws {
        BackupService.rounds = 1_000; defer { BackupService.rounds = 200_000 }
        let (src, _) = try setup()
        _ = try process(hdfc, src)
        _ = try process(hdfc.replacingOccurrences(of: "*1234", with: "*9999").replacingOccurrences(of: "534012345678", with: "111111111111"), src)
        let data = try BackupService.export(context: src.context, currencyCode: "INR", passphrase: "correct horse")
        let dst = try makeStore()
        try BackupService.restore(data, passphrase: "correct horse", context: dst.context)
        XCTAssertEqual(try dst.context.fetch(FetchDescriptor<Account>()).first?.last4, "1234")
        XCTAssertEqual(dst.count(SMSImport.self), 2)
        XCTAssertEqual(SMSImportService.pendingCount(context: dst.context), 1)
        XCTAssertEqual(try process(hdfc, dst), .duplicate)
        try dst.eraseAll()
        XCTAssertEqual(dst.count(SMSImport.self), 0)
    }
    func testViewModelPasteAndToggle() throws {
        let (store, _) = try setup()
        let vm = SMSImportViewModel(store: store)
        vm.reload()
        vm.pasteText = hdfc
        vm.importPasted()
        XCTAssertTrue(vm.lastOutcome?.hasPrefix("Saved") ?? false); XCTAssertEqual(vm.pasteText, "")
        vm.autoImport = false
        XCTAssertFalse(store.settings().autoImportSMS)
        vm.reload()
        XCTAssertFalse(vm.autoImport); XCTAssertEqual(vm.importedCount, 1)
    }
}

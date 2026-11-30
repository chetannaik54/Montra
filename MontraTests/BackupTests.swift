import XCTest
import SwiftData
@testable import Montra

@MainActor
final class BackupTests: XCTestCase {
    override func setUp() { BackupService.rounds = 1_000 }   // fast KDF for tests
    override func tearDown() { BackupService.rounds = 200_000 }

    private func populated() throws -> MontraStore {
        let store = try makeStore()
        let a = store.addAccount("Checking", opening: Decimal(string: "1500.55")!)
        let b = store.addAccount("Savings")
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let t = store.addTx(.expense, "42.42", account: a, category: food)
        t.subcategory = food.subcategories.first; t.payee = "Café ☕"; t.note = "ünïcode"
        store.addTx(.transfer, "100", account: a, to: b)
        let bud = Budget(amount: Decimal(string: "250.75")!, period: .weekly)
        store.context.insert(bud); bud.category = food
        try store.save()
        return store
    }

    func testRoundTripPreservesEverything() throws {
        let src = try populated()
        let data = try BackupService.export(context: src.context, currencyCode: "EUR", passphrase: "correct horse")

        let dst = try makeStore()
        dst.addAccount("Junk"); try dst.save()
        try BackupService.restore(data, passphrase: "correct horse", context: dst.context)
        try dst.save()

        XCTAssertEqual(dst.count(Account.self), 2)
        XCTAssertEqual(dst.count(Transaction.self), 2)
        XCTAssertEqual(dst.count(Budget.self), 1)
        XCTAssertEqual(dst.count(Category.self), src.count(Category.self))
        XCTAssertEqual(dst.count(Subcategory.self), src.count(Subcategory.self))
        XCTAssertEqual(dst.settings().currencyCode, "EUR")
        XCTAssertNil(try dst.context.fetch(FetchDescriptor<Account>()).first { $0.name == "Junk" })

        let a = try XCTUnwrap(dst.context.fetch(FetchDescriptor<Account>()).first { $0.name == "Checking" })
        XCTAssertEqual(a.openingBalance, Decimal(string: "1500.55")!)
        let t = try XCTUnwrap(dst.context.fetch(FetchDescriptor<Transaction>()).first { $0.kind == .expense })
        XCTAssertEqual(t.amount, Decimal(string: "42.42")!)
        XCTAssertEqual(t.payee, "Café ☕")
        XCTAssertEqual(t.category?.name, "Food & Dining")
        XCTAssertNotNil(t.subcategory)
        let bud = try XCTUnwrap(dst.context.fetch(FetchDescriptor<Budget>()).first)
        XCTAssertEqual(bud.amount, Decimal(string: "250.75")!)
        XCTAssertEqual(bud.period, .weekly)
        XCTAssertTrue(try IntegrityService.check(context: dst.context).isEmpty)
    }

    func testWrongPassphraseFailsAndLeavesDataUntouched() throws {
        let src = try populated()
        let data = try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "correct horse")
        let dst = try makeStore(); dst.addAccount("Keep"); try dst.save()
        XCTAssertThrowsError(try BackupService.restore(data, passphrase: "wrong passphrase", context: dst.context)) {
            XCTAssertEqual($0 as? BackupError, .wrongPassphraseOrCorrupt)
        }
        XCTAssertThrowsError(try BackupService.restore(data, passphrase: "", context: dst.context))
        XCTAssertEqual(dst.count(Account.self), 1)
    }

    func testTamperedFileDetected() throws {
        let src = try populated()
        var data = try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "correct horse")
        data[data.count - 5] ^= 0xFF
        XCTAssertThrowsError(try BackupService.decrypt(data, passphrase: "correct horse")) {
            XCTAssertEqual($0 as? BackupError, .wrongPassphraseOrCorrupt)
        }
    }

    func testNotABackupAndShortPassphrase() throws {
        XCTAssertThrowsError(try BackupService.decrypt(Data("hello world, definitely not a backup file".utf8), passphrase: "whatever1")) {
            XCTAssertEqual($0 as? BackupError, .notABackup)
        }
        let src = try populated()
        XCTAssertThrowsError(try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "short")) {
            XCTAssertEqual($0 as? BackupError, .passphraseTooShort)
        }
    }

    func testBackupIsEncryptedNotPlaintext() throws {
        let src = try populated()
        let data = try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "correct horse")
        XCTAssertNil(data.range(of: Data("Checking".utf8)))
        XCTAssertNil(data.range(of: Data("42.42".utf8)))
    }

    func testInconsistentPayloadRejectedBeforeAnyDeletion() throws {
        let src = try populated()
        var payload = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        payload.transactions[0].accountID = UUID()      // dangling reference
        let data = try BackupService.encrypt(payload, passphrase: "correct horse")

        let dst = try makeStore(); dst.addAccount("Keep"); try dst.save()
        XCTAssertThrowsError(try BackupService.restore(data, passphrase: "correct horse", context: dst.context)) {
            guard case .invalidData = $0 as? BackupError else { return XCTFail("wrong error \($0)") }
        }
        XCTAssertEqual(dst.count(Account.self), 1)
    }

    func testValidateCatchesBadAmountsAndDuplicates() throws {
        let src = try populated()
        var p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.transactions[0].amount = "-3"
        XCTAssertThrowsError(try BackupService.validate(p))
        p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.accounts.append(p.accounts[0])
        XCTAssertThrowsError(try BackupService.validate(p))
    }

    func testFutureFormatRejected() throws {
        let src = try populated()
        var p = try BackupService.makePayload(context: src.context, currencyCode: "USD")
        p.formatVersion = 99
        let data = try BackupService.encrypt(p, passphrase: "correct horse")
        XCTAssertThrowsError(try BackupService.decrypt(data, passphrase: "correct horse")) {
            XCTAssertEqual($0 as? BackupError, .unsupportedVersion(99))
        }
    }
}

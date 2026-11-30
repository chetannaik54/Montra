import XCTest
import SwiftData
@testable import Montra

@MainActor
final class IntegrityTests: XCTestCase {
    func testCleanStoreHasNoIssues() throws {
        let store = try makeStore()
        let a = store.addAccount("A"), b = store.addAccount("B")
        store.addTx(.expense, "5", account: a, category: store.category("Food & Dining"))
        store.addTx(.transfer, "5", account: a, to: b)
        try store.save()
        XCTAssertTrue(try IntegrityService.check(context: store.context).isEmpty)
    }

    func testDetectsAndRepairsInconsistencies() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let salary = try XCTUnwrap(store.category("Salary"))
        let t1 = store.addTx(.expense, "5", account: a, category: salary)          // wrong kind
        let t2 = store.addTx(.expense, "5", account: a, to: a, category: food)      // destination on non-transfer
        t2.subcategory = store.category("Transport")?.subcategories.first            // mismatched sub
        let orphan = store.addTx(.expense, "5", account: a); orphan.account = nil   // unrepairable
        try store.save()

        let issues = try IntegrityService.check(context: store.context)
        let kinds = Set(issues.map(\.kind))
        XCTAssertTrue(kinds.isSuperset(of: [.categoryKindMismatch, .unexpectedDestination, .subcategoryMismatch, .missingAccount]))

        let fixed = try IntegrityService.repair(context: store.context)
        XCTAssertGreaterThanOrEqual(fixed, 3)
        XCTAssertNil(t1.category)
        XCTAssertNil(t2.destinationAccount)
        XCTAssertNil(t2.subcategory)
        let remaining = try IntegrityService.check(context: store.context)
        XCTAssertEqual(remaining.map(\.kind), [.missingAccount])
        XCTAssertFalse(remaining[0].isRepairable)
    }

    func testDetectsInvalidTransfersAndAmounts() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        store.addTx(.transfer, "5", account: a)
        let neg = store.addTx(.expense, "5", account: a); neg.amount = -1
        try store.save()
        let kinds = Set(try IntegrityService.check(context: store.context).map(\.kind))
        XCTAssertTrue(kinds.contains(.invalidTransfer))
        XCTAssertTrue(kinds.contains(.nonPositiveAmount))
    }

    func testDuplicateSettingsRepaired() throws {
        let store = try makeStore()
        store.context.insert(FinancialSettings())
        try store.save()
        XCTAssertTrue(try IntegrityService.check(context: store.context).contains { $0.kind == .duplicateSettings })
        try IntegrityService.repair(context: store.context)
        XCTAssertEqual(store.count(FinancialSettings.self), 1)
    }
}

import XCTest
import SwiftData
@testable import Montra

@MainActor
final class ModelRelationshipTests: XCTestCase {
    func testSeedingCreatesDefaultsOnceAndIsIdempotent() throws {
        let store = try makeStore()
        let n = store.count(Category.self)
        XCTAssertEqual(n, DefaultDataSeeder.seeds.count)
        XCTAssertGreaterThan(store.count(Subcategory.self), 0)
        try store.bootstrap()
        try store.bootstrap()
        XCTAssertEqual(store.count(Category.self), n)
        XCTAssertEqual(store.count(FinancialSettings.self), 1)
    }

    func testDeletingAccountCascadesItsTransactions() throws {
        let store = try makeStore()
        let a = store.addAccount("A"), b = store.addAccount("B")
        store.addTx(.expense, "10", account: a)
        store.addTx(.expense, "20", account: b)
        try store.save()
        AccountService.delete(a, context: store.context)
        try store.save()
        XCTAssertEqual(store.count(Account.self), 1)
        XCTAssertEqual(store.count(Transaction.self), 1)
    }

    func testDeletingAccountRemovesIncomingTransfersToIt() throws {
        let store = try makeStore()
        let a = store.addAccount("A", opening: 100), b = store.addAccount("B")
        store.addTx(.transfer, "40", account: a, to: b)
        try store.save()
        AccountService.delete(b, context: store.context)
        try store.save()
        XCTAssertEqual(store.count(Transaction.self), 0)
        XCTAssertTrue(try IntegrityService.check(context: store.context).isEmpty)
        // A's balance returns to its opening balance — no phantom outflow.
        let vals = try store.context.fetch(FetchDescriptor<Transaction>()).map(\.value)
        XCTAssertEqual(FinanceCalculator.balance(accountID: a.id, opening: 100, transactions: vals), 100)
    }

    func testDeletingCategoryKeepsTransactionsUncategorizedAndCascadesSubsAndBudgets() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let subCount = food.subcategories.count
        XCTAssertGreaterThan(subCount, 0)
        let t = store.addTx(.expense, "12", account: a, category: food)
        t.subcategory = food.subcategories.first
        let budget = Budget(amount: 100)
        store.context.insert(budget); budget.category = food
        try store.save()
        let subsBefore = store.count(Subcategory.self)

        store.context.delete(food)
        try store.save()

        XCTAssertEqual(store.count(Transaction.self), 1)
        XCTAssertNil(t.category)
        XCTAssertNil(t.subcategory)
        XCTAssertEqual(store.count(Budget.self), 0)
        XCTAssertEqual(store.count(Subcategory.self), subsBefore - subCount)
    }

    func testDeletingSubcategoryNullifiesTransactionSubcategory() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let sub = try XCTUnwrap(food.subcategories.first)
        let t = store.addTx(.expense, "5", account: a, category: food)
        t.subcategory = sub
        try store.save()
        store.context.delete(sub)
        try store.save()
        XCTAssertNil(t.subcategory)
        XCTAssertEqual(t.category?.id, food.id)
    }

    func testDecimalPersistsWithoutLoss() throws {
        let store = try makeStore()
        let a = store.addAccount("A", opening: Decimal(string: "1234567.89")!)
        store.addTx(.expense, "0.01", account: a)
        try store.save()
        let fresh = ModelContext(store.container)   // independent context: reads what was actually persisted
        let fetched = try XCTUnwrap(fresh.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(fetched.openingBalance, Decimal(string: "1234567.89")!)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Transaction>()).first?.amount, Decimal(string: "0.01")!)
    }

    func testPhase2EntitiesCascade() throws {
        let store = try makeStore()
        let loan = Loan(name: "Car", principal: 1000, annualInterestRate: 8, tenureMonths: 12)
        store.context.insert(loan)
        let emi = EMI(installmentNumber: 1, dueDate: Date(), amount: 90, principalComponent: 80, interestComponent: 10)
        store.context.insert(emi); emi.loan = loan
        try store.save()
        store.context.delete(loan)
        try store.save()
        XCTAssertEqual(store.count(EMI.self), 0)
    }
}

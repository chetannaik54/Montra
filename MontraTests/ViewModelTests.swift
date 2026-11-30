import XCTest
import SwiftData
@testable import Montra

@MainActor
final class ViewModelTests: XCTestCase {
    func testTransactionFormRejectsInvalidInput() throws {
        let store = try makeStore()
        let a = store.addAccount("A"); try store.save()
        let vm = TransactionFormViewModel(store: store, defaultAccountID: a.id)
        vm.amountText = "0"
        XCTAssertFalse(vm.save())
        XCTAssertEqual(vm.errorMessage, ValidationError.invalidAmount.errorDescription)
        vm.amountText = "10.999"
        XCTAssertFalse(vm.save())
        XCTAssertEqual(store.count(Transaction.self), 0)
    }

    func testTransactionFormSavesExpenseAndUpdatesBalance() throws {
        let store = try makeStore()
        let a = store.addAccount("A", opening: 100); try store.save()
        let vm = TransactionFormViewModel(store: store, defaultAccountID: a.id)
        vm.amountText = "25.50"
        vm.categoryID = store.category("Food & Dining")?.id
        XCTAssertTrue(vm.save())
        let accounts = AccountsViewModel(store: store); accounts.reload()
        XCTAssertEqual(accounts.rows.first?.balance, Decimal(string: "74.50"))
    }

    func testTransferValidation() throws {
        let store = try makeStore()
        let a = store.addAccount("A"), b = store.addAccount("B"); try store.save()
        let vm = TransactionFormViewModel(store: store, defaultAccountID: a.id)
        vm.kind = .transfer
        vm.amountText = "5"
        XCTAssertFalse(vm.save())                       // no destination
        vm.destinationID = a.id
        XCTAssertFalse(vm.save())                       // same account
        vm.destinationID = b.id
        XCTAssertTrue(vm.save())
        XCTAssertEqual(store.count(Transaction.self), 1)
    }

    func testChangingKindClearsMismatchedCategory() throws {
        let store = try makeStore()
        let a = store.addAccount("A"); try store.save()
        let vm = TransactionFormViewModel(store: store, defaultAccountID: a.id)
        vm.categoryID = store.category("Food & Dining")?.id
        vm.kind = .income
        XCTAssertNil(vm.categoryID)
    }

    func testCategoryDuplicateNameRejected() throws {
        let store = try makeStore()
        let vm = CategoryFormViewModel(store: store)
        vm.name = "food & dining"
        XCTAssertFalse(vm.save())
    }

    func testCategorySubcategorySyncPreservesExistingRows() throws {
        let store = try makeStore()
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let groceries = try XCTUnwrap(food.subcategories.first { $0.name == "Groceries" })
        let vm = CategoryFormViewModel(store: store, editing: food)
        vm.subcategoryNames = ["Groceries", "Snacks"]
        XCTAssertTrue(vm.save())
        XCTAssertTrue(food.subcategories.contains { $0.id == groceries.id })
        XCTAssertEqual(Set(food.subcategories.map(\.name)), ["Groceries", "Snacks"])
    }

    func testBudgetFormRejectsDuplicateAndInvalid() throws {
        let store = try makeStore()
        let vm = BudgetFormViewModel(store: store)
        vm.amountText = "-1"
        XCTAssertFalse(vm.save())
        vm.amountText = "500"
        XCTAssertTrue(vm.save())
        let dup = BudgetFormViewModel(store: store)
        dup.amountText = "300"
        XCTAssertFalse(dup.save())                       // second overall monthly budget
    }

    func testBudgetRowsReflectSpending() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        let food = try XCTUnwrap(store.category("Food & Dining"))
        let b = Budget(amount: 100); store.context.insert(b); b.category = food
        store.addTx(.expense, "85", account: a, category: food)
        store.addTx(.expense, "500", account: a, category: store.category("Travel"))
        try store.save()
        let vm = BudgetsViewModel(store: store); vm.reload()
        XCTAssertEqual(vm.rows.count, 1)
        XCTAssertEqual(vm.rows[0].progress.spent, 85)
        XCTAssertEqual(vm.rows[0].progress.status, .warning)
    }

    func testAccountDuplicateNameRejected() throws {
        let store = try makeStore()
        store.addAccount("Cash"); try store.save()
        let vm = AccountFormViewModel(store: store)
        vm.name = " cash "
        XCTAssertFalse(vm.save())
    }

    func testTransactionsSearchAndFilter() throws {
        let store = try makeStore()
        let a = store.addAccount("A")
        let t1 = store.addTx(.expense, "5", account: a); t1.payee = "Starbucks"
        let t2 = store.addTx(.income, "50", account: a); t2.note = "refund"
        try store.save()
        let vm = TransactionsViewModel(store: store); vm.reload()
        vm.searchText = "star"
        XCTAssertEqual(vm.filtered.count, 1)
        vm.searchText = ""; vm.kindFilter = .income
        XCTAssertEqual(vm.filtered.map(\.id), [t2.id])
    }
}

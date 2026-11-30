import XCTest
import SwiftData
@testable import Montra

@MainActor
final class OnboardingTests: XCTestCase {
    func testFreshStoreNeedsOnboardingAndCompletionPersists() throws {
        let store = try makeStore()
        let env = AppEnvironment(store: store, lock: AppLockService(store: InMemorySecureStore()))
        XCTAssertTrue(env.needsOnboarding)
        env.completeOnboarding()
        XCTAssertFalse(env.needsOnboarding)
        // A new environment over the same store (≈ app restart) must not show onboarding again.
        let again = AppEnvironment(store: store, lock: AppLockService(store: InMemorySecureStore()))
        XCTAssertFalse(again.needsOnboarding)
        XCTAssertTrue(ModelContext(store.container).fetchOrEmpty(FinancialSettings.self).first?.hasCompletedOnboarding ?? false)
    }

    func testStepNavigation() throws {
        let vm = OnboardingViewModel(store: try makeStore())
        XCTAssertEqual(vm.step, .welcome)
        vm.back()
        XCTAssertEqual(vm.step, .welcome)
        vm.next(); vm.next(); vm.next()
        XCTAssertEqual(vm.step, .account)
        XCTAssertTrue(vm.isLastStep)
        vm.next()
        XCTAssertEqual(vm.step, .account)
        vm.back()
        XCTAssertEqual(vm.step, .security)
    }

    func testCurrencyIsSavedBeforeFirstAccount() throws {
        let store = try makeStore()
        let vm = OnboardingViewModel(store: store)
        vm.currencyCode = "EUR"
        vm.next(); vm.next(); vm.next()
        vm.accountForm.name = "Checking"
        vm.accountForm.balanceText = "250.75"
        XCTAssertTrue(vm.finish())
        XCTAssertEqual(store.settings().currencyCode, "EUR")
        let account = try XCTUnwrap(store.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(account.currencyCode, "EUR")
        XCTAssertEqual(account.openingBalance, Decimal(string: "250.75")!)
    }

    func testSkippingAccountCreatesNothing() throws {
        let store = try makeStore()
        let vm = OnboardingViewModel(store: store)
        XCTAssertFalse(vm.hasAccountInput)
        XCTAssertTrue(vm.finish())
        XCTAssertEqual(store.count(Account.self), 0)
    }

    func testInvalidBalanceBlocksFinish() throws {
        let store = try makeStore()
        let vm = OnboardingViewModel(store: store)
        vm.accountForm.name = "Cash"
        vm.accountForm.balanceText = "12.345"
        XCTAssertFalse(vm.finish())
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertEqual(store.count(Account.self), 0)
    }

    func testEraseAllReturnsToOnboarding() throws {
        let store = try makeStore()
        let env = AppEnvironment(store: store, lock: AppLockService(store: InMemorySecureStore()))
        env.completeOnboarding()
        try store.eraseAll()
        env.refreshOnboarding()
        XCTAssertTrue(env.needsOnboarding)
        XCTAssertEqual(store.count(Category.self), DefaultDataSeeder.seeds.count)   // defaults re-seeded
    }

    func testRestoreMarksOnboardingComplete() throws {
        BackupService.rounds = 1_000; defer { BackupService.rounds = 200_000 }
        let src = try makeStore(); src.addAccount("A"); try src.save()
        let data = try BackupService.export(context: src.context, currencyCode: "USD", passphrase: "correct horse")
        let dst = try makeStore()
        XCTAssertFalse(dst.settings().hasCompletedOnboarding)
        try BackupService.restore(data, passphrase: "correct horse", context: dst.context)
        XCTAssertTrue(dst.settings().hasCompletedOnboarding)
    }
}

private extension ModelContext {
    func fetchOrEmpty<T: PersistentModel>(_ type: T.Type) -> [T] { (try? fetch(FetchDescriptor<T>())) ?? [] }
}

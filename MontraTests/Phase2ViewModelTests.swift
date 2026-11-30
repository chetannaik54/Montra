import XCTest
import SwiftData
@testable import Montra

@MainActor
final class Phase2ViewModelTests: XCTestCase {
    func dec(_ s: String) -> Decimal { Decimal(string: s)! }

    func testLoanFormPreviewAndValidation() throws {
        let store = try makeStore(); store.addAccount("Main"); try store.save()
        let vm = LoanFormViewModel(store: store)
        XCTAssertNil(vm.previewEMI)
        vm.name = "Car"; vm.principalText = "100000"; vm.rateText = "12"; vm.monthsText = "12"
        XCTAssertEqual(vm.previewEMI, dec("8884.88"))
        XCTAssertNotNil(vm.previewInterest)
        vm.monthsText = "0"
        XCTAssertFalse(vm.save()); XCTAssertEqual(store.count(Loan.self), 0)
        vm.monthsText = "12"; vm.rateText = "150"
        XCTAssertFalse(vm.save())
        vm.rateText = "12"; vm.principalText = "-1"
        XCTAssertFalse(vm.save())
        vm.principalText = "100000"
        XCTAssertTrue(vm.save())
        XCTAssertEqual(store.count(EMI.self), 12)
    }

    func testCardCreationBacksWithAccountAndTracksUtilization() throws {
        let store = try makeStore()
        let form = CardFormViewModel(store: store)
        form.name = "Visa"; form.limitText = "1000"; form.owedText = "250"; form.statementDay = 5; form.dueDay = 25
        XCTAssertTrue(form.save())
        let acc = try XCTUnwrap(store.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(acc.type, .creditCard); XCTAssertEqual(acc.openingBalance, -250)
        store.addTx(.expense, "150", account: acc); try store.save()
        let vm = CardsViewModel(store: store); vm.reload()
        let row = try XCTUnwrap(vm.rows.first)
        XCTAssertEqual(row.owed, 400); XCTAssertEqual(row.utilization, dec("0.4")); XCTAssertEqual(row.available, 600)
        // paying the card down reduces what is owed
        let bank = store.addAccount("Bank", opening: 1000)
        store.addTx(.transfer, "400", account: bank, to: acc); try store.save()
        vm.reload()
        XCTAssertEqual(vm.rows.first?.owed, 0)
        // deleting the card (not the account) keeps account history
        vm.delete(row.card)
        XCTAssertEqual(store.count(CreditCard.self), 0); XCTAssertEqual(store.count(Account.self), 2)
    }
    func testCardFormValidation() throws {
        let store = try makeStore()
        let f = CardFormViewModel(store: store)
        XCTAssertFalse(f.save())
        f.name = "X"; f.limitText = "0"; XCTAssertFalse(f.save())
        f.limitText = "100"; f.owedText = "-5"; XCTAssertFalse(f.save())
        f.owedText = ""; f.rateText = "abc"; XCTAssertFalse(f.save())
        f.rateText = ""; XCTAssertTrue(f.save())
    }

    func testGoalContributionRules() throws {
        let store = try makeStore()
        let f = GoalFormViewModel(store: store)
        f.name = "Trip"; f.targetText = "1000"; f.savedText = "100"
        XCTAssertTrue(f.save())
        let vm = GoalsViewModel(store: store); vm.reload()
        let g = try XCTUnwrap(vm.goals.first)
        XCTAssertTrue(vm.contribute(g, amountText: "200.50", withdraw: false))
        XCTAssertEqual(g.savedAmount, dec("300.50"))
        XCTAssertFalse(vm.contribute(g, amountText: "500", withdraw: true))        // more than saved
        XCTAssertFalse(vm.contribute(g, amountText: "-5", withdraw: false))
        XCTAssertFalse(vm.contribute(g, amountText: "1.234", withdraw: false))
        XCTAssertTrue(vm.contribute(g, amountText: "699.50", withdraw: false))
        XCTAssertTrue(g.isCompleted)
        XCTAssertTrue(vm.contribute(g, amountText: "1", withdraw: true))
        XCTAssertFalse(g.isCompleted)
        XCTAssertEqual(g.savedAmount, 999)
    }

    func testNetWorthViewModelCombinesEverything() throws {
        let store = try makeStore()
        let main = store.addAccount("Main", opening: 1000)
        store.addAccount("Card", opening: -200)
        store.addTx(.income, "500", account: main)
        let hidden = store.addAccount("Hidden", opening: 9999); hidden.includeInNetWorth = false
        store.context.insert(Asset(name: "House", currentValue: 50_000))
        store.context.insert(Liability(name: "Debt", outstandingAmount: 1000))
        _ = LoanService.create(name: "L", lender: "", principal: 2000, annualRatePercent: 0, months: 4, firstDue: Date(), account: nil, context: store.context)
        try store.save()
        let vm = NetWorthViewModel(store: store); vm.reload()
        XCTAssertEqual(vm.netWorth.accountAssets, 1500)
        XCTAssertEqual(vm.netWorth.accountLiabilities, 200)
        XCTAssertEqual(vm.netWorth.totalAssets, 51_500)
        XCTAssertEqual(vm.netWorth.totalLiabilities, 3200)
        XCTAssertEqual(vm.netWorth.net, 48_300)
    }

    func testSubscriptionTotalsIgnorePaused() throws {
        let store = try makeStore()
        for (n, amt, cyc, active) in [("A", "10", "monthly", true), ("B", "120", "yearly", true), ("C", "50", "monthly", false)] {
            let s = Subscription(name: n, amount: dec(amt), billingCycleRaw: cyc, nextBillingDate: Date()); s.isActive = active; store.context.insert(s)
        }
        try store.save()
        let vm = SubscriptionsViewModel(store: store); vm.reload()
        XCTAssertEqual(vm.monthlyTotal, 20); XCTAssertEqual(vm.annualTotal, 240)
    }

    func testRecurringFormPostsPastOccurrencesOnSave() throws {
        let store = try makeStore(); store.addAccount("Main"); try store.save()
        let f = RecurringFormViewModel(store: store)
        f.title = "Rent"; f.amountText = "100"
        f.startDate = Calendar.current.date(byAdding: .month, value: -2, to: Date())!
        XCTAssertTrue(f.save())
        XCTAssertGreaterThanOrEqual(store.count(Transaction.self), 2)
        f.title = ""; XCTAssertFalse(f.save())
    }
}

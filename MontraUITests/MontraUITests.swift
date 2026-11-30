import XCTest

final class MontraUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITesting"]       // in-memory store, app lock off
        app.launch()
    }

    /// Rows use combined accessibility elements, so match on label substring.
    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func tapTab(_ name: String) { app.tabBars.buttons[name].tap() }

    private func addAccount(name: String, balance: String) {
        tapTab("More")
        app.buttons["accountsLink"].tap()
        app.buttons["addAccountButton"].tap()
        let nameField = app.textFields["accountNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap(); nameField.typeText(name)
        let bal = app.textFields["accountBalanceField"]
        bal.tap(); bal.typeText(balance)
        app.buttons["saveAccountButton"].tap()
    }

    func testFirstRunShowsEmptyDashboard() {
        XCTAssertTrue(app.buttons["emptyAddAccountButton"].waitForExistence(timeout: 3))
    }

    func testCreateAccountAndExpenseUpdatesTransactionList() {
        addAccount(name: "Checking", balance: "1000")
        XCTAssertTrue(element(containing: "Checking").waitForExistence(timeout: 3))

        tapTab("Transactions")
        app.buttons["addTransactionButton"].tap()
        let amount = app.textFields["amountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 3))
        amount.tap(); amount.typeText("25.50")
        app.buttons["saveTransactionButton"].tap()

        let list = app.collectionViews["transactionList"]
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        XCTAssertTrue(list.cells.count >= 1)

        tapTab("Dashboard")
        XCTAssertTrue(element(containing: "Net Balance").waitForExistence(timeout: 3))
    }

    func testInvalidAmountShowsError() {
        addAccount(name: "Cash", balance: "10")
        tapTab("Transactions")
        app.buttons["addTransactionButton"].tap()
        app.buttons["saveTransactionButton"].tap()
        XCTAssertTrue(app.alerts["Something went wrong"].waitForExistence(timeout: 3))
    }

    func testCreateBudget() {
        tapTab("Budgets")
        app.buttons["addBudgetButton"].tap()
        let amount = app.textFields["budgetAmountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 3))
        amount.tap(); amount.typeText("500")
        app.buttons["saveBudgetButton"].tap()
        XCTAssertTrue(element(containing: "All Expenses").waitForExistence(timeout: 3))
    }

    func testCreateCategory() {
        tapTab("More")
        app.buttons["categoriesLink"].tap()
        app.buttons["addCategoryButton"].tap()
        let name = app.textFields["categoryNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Pets")
        app.buttons["saveCategoryButton"].tap()
        XCTAssertTrue(element(containing: "Pets").waitForExistence(timeout: 3))
    }

    func testSettingsShowsSecurityAndBackup() {
        tapTab("More")
        app.buttons["settingsLink"].tap()
        XCTAssertTrue(app.buttons["createBackupButton"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["restoreBackupButton"].exists)
        XCTAssertTrue(app.switches["appLockToggle"].exists)
    }

    func testReportsTabLoads() {
        tapTab("Reports")
        XCTAssertTrue(app.staticTexts["Spending by Category"].waitForExistence(timeout: 3))
    }

    // MARK: Onboarding (relaunches with -ShowOnboarding)

    private func launchOnboarding() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ShowOnboarding"]
        app.launch()
    }

    func testOnboardingCreatesFirstAccount() {
        launchOnboarding()
        XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 3))
        app.buttons["onboardingNext"].tap()                       // welcome -> currency
        app.buttons["currency-EUR"].tap()
        app.buttons["onboardingNext"].tap()                       // -> security
        app.buttons["onboardingNext"].tap()                       // "Not Now" -> account
        let name = app.textFields["onboardingAccountName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Checking")
        app.buttons["onboardingFinish"].tap()
        XCTAssertTrue(app.tabBars.buttons["Dashboard"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "Checking").waitForExistence(timeout: 3))
    }

    func testOnboardingCanBeSkipped() {
        launchOnboarding()
        for _ in 0..<3 { app.buttons["onboardingNext"].tap() }
        app.buttons["onboardingFinish"].tap()
        XCTAssertTrue(app.tabBars.buttons["Dashboard"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["emptyAddAccountButton"].waitForExistence(timeout: 3))
    }
}

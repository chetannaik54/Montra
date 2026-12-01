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
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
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
        openMore("categoriesLink")
        app.buttons["addCategoryButton"].tap()
        let name = app.textFields["categoryNameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Pets")
        app.buttons["saveCategoryButton"].tap()
        XCTAssertTrue(element(containing: "Pets").waitForExistence(timeout: 3))
    }

    func testSettingsShowsSecurityAndBackup() {
        openMore("settingsLink")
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

    // MARK: Phase 2 / 3 workflows

    /// Opens a row in the More tab, scrolling if it is below the fold.
    private func openMore(_ id: String) {
        tapTab("More")
        let row = app.buttons[id]
        var n = 0
        // Lazy lists don't render off-screen rows, so scroll first and only then look for the row.
        while (!row.exists || !row.isHittable) && n < 8 { app.swipeUp(); n += 1 }
        XCTAssertTrue(row.exists, "missing \(id)")
        row.tap()
    }

    func testAddSavingsGoal() {
        openMore("goalsLink")
        app.buttons["addGoalButton"].tap()
        let name = app.textFields["goalName"]; XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Trip")
        let target = app.textFields["goalTarget"]; target.tap(); target.typeText("1000")
        app.buttons["saveGoal"].tap()
        XCTAssertTrue(element(containing: "Trip").waitForExistence(timeout: 3))
    }

    func testAddSubscription() {
        openMore("subscriptionsLink")
        app.buttons["addSubscriptionButton"].tap()
        let name = app.textFields["subscriptionName"]; XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Netflix")
        let amount = app.textFields["subscriptionAmount"]; amount.tap(); amount.typeText("15.99")
        app.buttons["saveSubscription"].tap()
        XCTAssertTrue(element(containing: "Netflix").waitForExistence(timeout: 3))
    }

    func testAddLoanCreatesSchedule() {
        openMore("loansLink")
        app.buttons["addLoanButton"].tap()
        let name = app.textFields["loanName"]; XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Car")
        for (id, text) in [("loanPrincipal", "12000"), ("loanRate", "0"), ("loanMonths", "12")] {
            let f = app.textFields[id]; f.tap(); f.typeText(text)
        }
        app.buttons["saveLoan"].tap()
        let row = element(containing: "Car")
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        XCTAssertTrue(app.buttons["payEMI1"].waitForExistence(timeout: 3))
    }

    func testQuickAddCreatesTransaction() {
        addAccount(name: "Main", balance: "500")
        tapTab("Transactions")
        app.buttons["quickAddButton"].tap()
        let field = app.textFields["quickAddField"].exists ? app.textFields["quickAddField"] : app.textViews["quickAddField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap(); field.typeText("spent 12.50 on coffee at Starbucks")
        XCTAssertTrue(element(containing: "Understood").waitForExistence(timeout: 3))
        app.buttons["quickAddSave"].tap()
        XCTAssertTrue(element(containing: "Starbucks").waitForExistence(timeout: 3))
    }

    func testInsightsAndForecastLoad() {
        openMore("insightsLink")
        XCTAssertTrue(element(containing: "Financial health score").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        openMore("forecastLink")
        XCTAssertTrue(element(containing: "Projected balance").waitForExistence(timeout: 5))
    }

    func testExportProducesShareableFile() {
        openMore("exportLink")
        app.buttons["createCSV"].tap()
        XCTAssertTrue(app.buttons["shareExport"].waitForExistence(timeout: 5))
    }

    func testSMSImportPasteReviewAndSave() {
        addAccount(name: "Main", balance: "500")
        openMore("smsImportLink")
        let field = app.textFields["smsPasteField"].exists ? app.textFields["smsPasteField"] : app.textViews["smsPasteField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap(); field.typeText("Sent Rs.500.00 From HDFC Bank A/C *1234 To SWIGGY On 01/12/25 Ref 534012345678")
        app.buttons["smsImportButton"].tap()
        XCTAssertTrue(element(containing: "Needs review").waitForExistence(timeout: 3))     // no account has digits 1234
        element(containing: "Swiggy").tap()
        XCTAssertTrue(app.buttons["reviewSave"].waitForExistence(timeout: 3))
        app.buttons["reviewSave"].tap()
        XCTAssertTrue(element(containing: "Imported so far").waitForExistence(timeout: 3))
        tapTab("Transactions")
        XCTAssertTrue(element(containing: "Swiggy").waitForExistence(timeout: 3))
    }
}

import XCTest

/// The Apps list and the custom decision from the sidebar, on demo data (no network). The Run button follows the form.
@MainActor
final class DecisionsTests: XCTestCase {
    private func openApps(_ app: XCUIApplication) {
        // iPhone: the Apps tab. iPad: a row of the sidebar, open in landscape only.
        let row = app.appsEntry
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10))
    }

    func testTheAppsListEndsWithTheCustomDecision() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        openApps(app)
        XCTAssertTrue(app.buttons["apps-tile-email-triage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["apps-tile-custom"].exists)
    }

    func testTheListHasSectionsAndTheCustomDecisionLeadsTheDecisions() {
        let app = XCUIApplication.launchedOnDemoData()
        openApps(app)
        let custom = app.buttons["apps-tile-custom"]
        let email = app.buttons["apps-tile-email-triage"]
        XCTAssertTrue(custom.waitForExistence(timeout: 5) && email.exists)
        XCTAssertTrue(app.buttons["apps-extract"].exists, "Extract is a row of the same list")
        XCTAssertLessThan(app.buttons["apps-extract"].frame.minY, custom.frame.minY, "Read & extract comes before Decide")
        XCTAssertLessThan(custom.frame.minY, email.frame.minY, "the custom decision is the first of the decisions")
    }

    func testACustomDecisionSavesAsAnAppAndDeletes() {
        let app = XCUIApplication.launchedOnDemoData()
        openApps(app)
        app.buttons["apps-tile-custom"].tap()
        XCTAssertTrue(app.navigationBars["Custom decision"].waitForExistence(timeout: 10))
        let sample = app.buttons["decisions-sample-Email"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        sample.tap()
        let save = app.buttons["decisions-save-app"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "a custom decision with questions can be saved")
        var swipes = 0
        while !save.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }
        save.tap()
        let alert = app.alerts["Save as app"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Refunds")
        alert.buttons["Save"].tap()

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'apps-saved-'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the saved app is on the list")
        app.choose("Delete", fromMenuOf: saved)
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5), "Delete in the menu removes it")
        app.buttons["undo"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "Undo puts it back")

        saved.tap()
        let page = app.navigationBars["Refunds"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "a tap opens the saved app")
        let delete = app.buttons["decisions-delete-app"]
        app.scrollPage(under: page, until: delete)
        delete.tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 5), "deleting it from its page goes back to the list")
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5), "and it is gone")
    }

    func testRecentOpensTheListOfEarlierRunsAndCloseReturns() {
        let app = XCUIApplication.launchedOnDemoData()
        openApps(app)
        app.buttons["apps-tile-email-triage"].tap()
        XCTAssertTrue(app.navigationBars["Email triage"].waitForExistence(timeout: 10))
        let recent = app.buttons["decisions-recent"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5), "the bar has Recent")
        recent.tap()
        let sheet = app.navigationBars["Recent"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the Recent list opened")
        sheet.buttons["Close"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Close returns to the app")
        XCTAssertTrue(app.navigationBars["Email triage"].exists, "back on the app")
    }

    func testAnAppRunsFromAPastedTextAndAnswersInAWord() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        openApps(app)
        app.buttons["apps-tile-email-triage"].tap()
        XCTAssertTrue(app.navigationBars["Email triage"].waitForExistence(timeout: 10))
        let run = app.buttons["decisions-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertFalse(run.isEnabled, "Run needs something to judge")

        let sample = app.buttons["decisions-sample-Needs a reply"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        sample.tap()
        XCTAssertTrue(run.isEnabled)
        run.tap()
        XCTAssertTrue(app.descendants(matching: .any)["decisions-result-line"].waitForExistence(timeout: 10))
    }

    func testTheFirstDecisionAsksBeforeTheTextGoesToAnyRouter() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoAskCloudConsent", "YES"]
        app.launch()
        openApps(app)
        app.buttons["apps-tile-email-triage"].tap()
        let sample = app.buttons["decisions-sample-Needs a reply"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        sample.tap()
        app.buttons["decisions-run"].tap()
        let alert = app.alerts["Send messages to cloud models?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "the app asks first")
        XCTAssertFalse(app.descendants(matching: .any)["decisions-result-line"].exists)
        alert.buttons["Allow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["decisions-result-line"].waitForExistence(timeout: 10), "then it runs")
    }

    func testDecideAboutThisCarriesTheComposerTextIntoTheCustomDecision() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        let input = app.descendants(matching: .any)["composer.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText("Should I reply today")
        XCTAssertTrue(app.openPlusMore(), "+ has More")
        let item = app.buttons["composer.decide"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Decide about this is in + › More")
        item.tap()
        XCTAssertTrue(app.navigationBars["Custom decision"].waitForExistence(timeout: 10))
        let state = app.descendants(matching: .any)["decisions-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 5))
        XCTAssertEqual(state.value as? String, "Should I reply today")
    }

    func testAddingAYesNoQuestionEnablesRunInTheCustomDecision() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        openApps(app)
        app.buttons["apps-tile-custom"].tap()
        XCTAssertTrue(app.navigationBars["Custom decision"].waitForExistence(timeout: 10))
        let run = app.buttons["decisions-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertFalse(run.isEnabled, "Run needs text and a question")

        let state = app.descendants(matching: .any)["decisions-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 5), "the text field opens the form")
        state.tap()
        state.typeText("Please refund my order today")

        // The keyboard covers the lower rows; scroll the form until Add question can take the tap.
        let add = app.buttons["decisions-add-question"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the questions section has an Add question menu")
        var swipes = 0
        while !add.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }
        add.tap()
        let yesNo = app.buttons["Yes/No"]
        XCTAssertTrue(yesNo.waitForExistence(timeout: 5), "the menu offers a yes/no question")
        yesNo.tap()

        let prompt = app.descendants(matching: .any)["decisions-question-prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "the new question has a prompt field")
        swipes = 0
        while !prompt.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }
        prompt.tap()
        prompt.typeText("Is this urgent?")

        XCTAssertTrue(run.waitForExistence(timeout: 5), "Run stays at the bottom")
        XCTAssertTrue(run.isEnabled, "text and one written question are enough to run")
    }
}

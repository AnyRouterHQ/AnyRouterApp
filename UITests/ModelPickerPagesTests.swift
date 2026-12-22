import XCTest

@MainActor
final class ModelPickerPagesTests: XCTestCase {
    private func openPicker(_ app: XCUIApplication) -> XCUIElement {
        let title = app.buttons["Model"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5), "the picker opened")
        return tabs
    }

    func testSignedOutEveryCloudModelIsUnderNotAvailableWithASignInReason() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoSignedOut", "YES"])
        let tabs = openPicker(app)
        tabs.buttons["AnyRouter"].tap()
        XCTAssertTrue(app.buttons["model-picker.sign-in"].waitForExistence(timeout: 10), "the tab offers sign in")
        XCTAssertFalse(app.buttons["model-row.anyrouter/openai/gpt-5"].exists, "nothing is usable signed out")
        let notAvailable = app.buttons["model-picker.not-available"]
        XCTAssertTrue(notAvailable.waitForExistence(timeout: 5))
        notAvailable.tap()
        let row = app.buttons["unavailable-row.anyrouter/openai/gpt-5"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "GPT-5 is listed as not available")
        XCTAssertTrue(row.label.contains("Sign in to use"), "with the reason: \(row.label)")
        row.tap()
        XCTAssertTrue(app.buttons["cloud-signin.sign-in"].waitForExistence(timeout: 5), "tapping offers to sign in")
        app.buttons["cloud-signin.not-now"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Not now goes back to the list it came from")
    }

    func testARouterDetailOpensTheModelsItRoutesTo() {
        let app = XCUIApplication.launchedOnDemoData()
        let tabs = openPicker(app)
        tabs.buttons["AnyRouter"].tap()
        let row = app.buttons["model-row.anyrouter/anyrouter/auto"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "AnyRouter Auto is listed")
        app.choose("Details", fromMenuOf: row)
        let routing = app.buttons["Models it routes to"]
        XCTAssertTrue(routing.waitForExistence(timeout: 10), "a router's page links to the models it picks from")
        routing.tap()
        let page = app.navigationBars["Models it routes to"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "the page with those models opened")
        page.buttons["BackButton"].tap()
        XCTAssertTrue(routing.waitForExistence(timeout: 5), "back returns to the router's page")
    }
}

import XCTest

@MainActor
final class SearchTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        return app
    }

    private func openSearch(_ app: XCUIApplication) -> XCUIElement {
        let row = app.buttons["sidebar.search"]
        app.revealSidebar(whenVisible: row)
        row.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search screen opens")
        return field
    }

    func testSearchOpensFocusedAndAResultOpensTheChat() {
        let app = launch()
        let field = openSearch(app)
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the field has focus without a tap")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard is up")

        // Only the rows of this screen: the chat list that it covers is in the tree too, with the same chats (verify-ui 51218726776).
        let rows = app.collectionViews["search.list"].buttons
        let other = rows.matching(NSPredicate(format: "label CONTAINS[c] %@", "Rust or Go")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5), "every chat is listed before the search")
        field.typeText("lisbon")
        XCTAssertTrue(other.waitForNonExistence(timeout: 5), "non-matches are gone")
        let result = rows.matching(NSPredicate(format: "label CONTAINS[c] %@", "Trip ideas for Lisbon")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()

        XCTAssertFalse(app.searchFields.firstMatch.waitForExistence(timeout: 2), "the search screen closes")
        let chat = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "relaxed 3 day plan")).firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 10), "the chat shows the picked conversation")
    }

    func testCloseButtonReturnsToTheSidebar() {
        let app = launch()
        _ = openSearch(app)
        // A toolbar Button(role: .close) drops its accessibility identifier; its label is "Close" (verify-ui 46166828054).
        // Every "Close" with its frame, in case the first is the search field's own clear or cancel X (46196494107: the
        // field stayed after the tap).
        let closes = app.buttons.matching(NSPredicate(format: "label == %@", "Close")).allElementsBoundByIndex
            .map { "\($0.frame)" }
        evidence(app, "search-1-before-close")
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        evidence(app, "search-2-after-close")
        XCTAssertTrue(app.buttons["sidebar.search"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields.firstMatch.waitForNonExistence(timeout: 5),
                      "the search screen is gone; Close buttons: \(closes)")
    }

    /// On iPhone ending the search closes the screen (e743b2c, c62c662), so a scroll that puts the keyboard down must not
    /// end it. iPhone only, like the rule: in an iPad sheet an inactive search field leaves the tree, so its absence
    /// says nothing there (verify-ui 46225799425).
    func testScrollingTheListKeepsTheScreen() throws {
        let app = launch()
        try skipUnlessCompact(app)
        _ = openSearch(app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rust or Go")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeUp()
        sleep(1)
        XCTAssertTrue(app.searchFields.firstMatch.exists, "the search screen is still there after a scroll")
    }

    func testRenameCancelledKeepsTheScreen() throws {
        let app = launch()
        try skipUnlessCompact(app)
        _ = openSearch(app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rust or Go")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.0)
        let rename = app.buttons["Rename"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "the row's menu offers Rename")
        rename.tap()
        let cancel = app.alerts.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "the Rename alert shows")
        cancel.tap()
        sleep(1)
        XCTAssertTrue(app.searchFields.firstMatch.exists, "the search screen is still there after Rename, Cancel")
    }

    func testNoMatchShowsTheSystemEmptyState() {
        let app = launch()
        let field = openSearch(app)
        field.typeText("qqqzzz")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch.waitForExistence(timeout: 5))
    }

    private func skipUnlessCompact(_ app: XCUIApplication) throws {
        if app.windows.firstMatch.frame.width > 600 { throw XCTSkip("the close-on-search-end rule is iPhone only") }
    }

    private func evidence(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("search")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

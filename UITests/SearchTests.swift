import UIKit
import XCTest

@MainActor
final class SearchTests: XCTestCase {
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        return app
    }

    private func openSearch(_ app: XCUIApplication) -> XCUIElement {
        let field = app.openChatSearch()
        XCTAssertTrue(field.exists, "the search opens")
        return field
    }

    func testSearchOpensFocusedAndAResultOpensTheChat() {
        let app = launch()
        let field = openSearch(app)
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the field has focus without a tap")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard is up")

        // Only the rows of this screen: the chat list that it covers is in the tree too, with the same chats (verify-ui 51218726776).
        let rows = app.collectionViews[isPhone ? "chats.list" : "search.list"].buttons
        let other = rows.matching(NSPredicate(format: "label CONTAINS[c] %@", "Rust or Go")).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5), "every chat is listed before the search")
        field.typeText("lisbon")
        XCTAssertTrue(other.waitForNonExistence(timeout: 5), "non-matches are gone")
        let result = rows.matching(NSPredicate(format: "label CONTAINS[c] %@", "Trip ideas for Lisbon")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()

        let chat = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "relaxed 3 day plan")).firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 10), "the chat shows the picked conversation")
    }

    func testCloseButtonReturnsToTheSidebar() throws {
        try XCTSkipIf(isPhone, "the iPhone list has the field itself, so there is no screen to close")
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

    func testNoMatchShowsTheSystemEmptyState() {
        let app = launch()
        let field = openSearch(app)
        field.typeText("qqqzzz")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch.waitForExistence(timeout: 5))
    }

    private func evidence(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("search")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

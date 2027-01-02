import UIKit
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
        let field = app.openChatSearch()
        XCTAssertTrue(field.exists, "the search opens")
        return field
    }

    func testSearchOpensFocusedAndAResultOpensTheChat() {
        let app = launch()
        let field = openSearch(app)
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the field has focus")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard is up")

        // Only the rows of this screen: the chat list that it covers is in the tree too, with the same chats (verify-ui 51218726776).
        let rows = app.collectionViews["chats.list"].buttons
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

    func testNoMatchShowsTheSystemEmptyState() {
        let app = launch()
        let field = openSearch(app)
        field.typeText("qqqzzz")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch.waitForExistence(timeout: 5))
    }

    func testTheSearchOfThePanelFindsChatsTasksAndBots() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = launch()
        let field = openSearch(app)
        field.typeText("Lisbon")
        let chat = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Trip ideas for Lisbon")).firstMatch
        let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "search.task.")).firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 5), "it finds chats")
        XCTAssertTrue(task.waitForExistence(timeout: 5), "it finds tasks")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Trip planner")
        let bot = app.buttons["search.bot.demo-agent-trip"]
        XCTAssertTrue(bot.waitForExistence(timeout: 5), "it finds bots")
        bot.tap()
        let header = app.element("chat.more")
        XCTAssertTrue(FlowWait.until(10) { header.exists && header.label.contains("Trip planner") }, "a bot opens its chat")
    }
}

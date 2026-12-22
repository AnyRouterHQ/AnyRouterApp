import XCTest

/// "Scroll to bottom not working" (operator): a long chat opens at its end, and the jump arrow brings the end into view
/// and goes away. The end is the last reply's footer sitting above the composer. With a
/// LazyVStack the jump landed on estimated row heights and the last row was not even laid out (bisect 46129022686).
@MainActor
final class ScrollEndTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoLongThread", "40"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20), "the long chat opens")
        return app
    }

    private func assertAtTheEnd(_ app: XCUIApplication, _ what: String) {
        sleep(2)
        // The More button of the last reply in the list.
        let menus = app.buttons.matching(identifier: "reply.more")
        XCTAssertTrue(menus.firstMatch.waitForExistence(timeout: 5), "\(what): the replies have a footer")
        let end = menus.element(boundBy: menus.count - 1)
        let input = app.descendants(matching: .any)["composer.input"]
        XCTAssertTrue(end.waitForExistence(timeout: 5), "\(what): the last reply's footer exists")
        XCTAssertTrue(end.isHittable, "\(what): the last reply's footer is on screen, not under the composer (footer \(end.frame), field \(input.frame))")
        XCTAssertLessThanOrEqual(end.frame.maxY, input.frame.minY, "\(what): the end sits above the composer")
        XCTAssertFalse(app.buttons["jump-to-latest"].exists, "\(what): no jump arrow at the end")
    }

    func testALongChatOpensAtItsEnd() {
        assertAtTheEnd(launch(), "open at launch")
    }

    func testTheJumpArrowBringsTheEnd() {
        let app = launch()
        for _ in 0..<3 { app.swipeDown() }
        let jump = app.buttons["jump-to-latest"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5), "the arrow shows away from the end")
        jump.tap()
        assertAtTheEnd(app, "after the jump arrow")
    }

    func testOpeningFromTheSidebarLandsAtTheEnd() {
        let app = launch()
        let other = app.staticTexts["Explain Swift actors"]
        app.revealSidebar(whenVisible: other)
        other.tap()
        let long = app.staticTexts["Long thread"]
        app.revealSidebar(whenVisible: long)
        long.tap()
        assertAtTheEnd(app, "opened from the sidebar")
    }

    /// A short chat opened from the list shows its last question and reply, not the empty room under them (the last turn
    /// is one view tall, screenshots 51022719615).
    func testAShortChatOpenedFromTheListShowsItsLastReply() {
        let app = launch()
        let short = app.staticTexts["Switch models in a chat"]
        app.revealSidebar(whenVisible: short)
        short.tap()
        // A selectable text carries its words as the value or the label (ScrollJumpTests).
        let words = "And one that runs on this phone?"
        let question = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10), "the chat opens")
        sleep(2)
        let bar = app.navigationBars.firstMatch.frame
        XCTAssertGreaterThanOrEqual(question.frame.minY, bar.maxY - 1, "the last question is under the top bar, not above the screen (\(question.frame))")
    }
}

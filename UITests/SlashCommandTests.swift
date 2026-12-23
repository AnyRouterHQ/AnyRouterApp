import XCTest

/// "/" in the message field lists the commands over the keyboard, and a whole command runs instead of being sent.
@MainActor
final class SlashCommandTests: XCTestCase {
    private let longChat = ["-ARDemoLongThread", "20"]

    private func row(_ command: String, in app: XCUIApplication) -> XCUIElement { app.buttons["mention.command/\(command)"] }

    private func typing(in extra: [String]) -> (app: XCUIApplication, input: XCUIElement) {
        let app = XCUIApplication.launchedOnDemoData(extra: extra)
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        input.tap()
        XCTAssertTrue(app.waitForKeyboard(present: true))
        return (app, input)
    }

    func testCompactRunsAndIsNotSent() {
        let (app, input) = typing(in: longChat)
        input.typeText("/")
        for command in ["model", "mode", "context", "compact", "voice", "new"] {
            XCTAssertTrue(row(command, in: app).waitForExistence(timeout: 5), "/ lists \(command)")
        }
        XCTAssertLessThanOrEqual(
            row("new", in: app).frame.maxY, app.element(UITestIDs.mentionPanel).frame.maxY + 1, "the last command is on screen in full")
        input.typeText("compact")
        XCTAssertTrue(row("model", in: app).waitForNonExistence(timeout: 5), "typing narrows the list")
        app.buttons[UITestIDs.composerAction].tap()
        XCTAssertTrue(app.element("compaction.card").waitForExistence(timeout: 20), "the chat is compacted")
        XCTAssertFalse(app.staticTexts["/compact"].exists, "and the command is not a message")
    }

    func testModeListsTheModesInTheSameList() {
        // The start page: its model takes tools, the one of the long chat does not.
        let (app, input) = typing(in: [])
        input.typeText("/")
        XCTAssertTrue(row("mode", in: app).waitForExistence(timeout: 5))
        row("mode", in: app).tap()
        XCTAssertTrue(row("chat", in: app).waitForExistence(timeout: 5), "Mode goes on in the same list")
        row("chat", in: app).tap()
        XCTAssertTrue(app.element(UITestIDs.mentionPanel).waitForNonExistence(timeout: 5), "a choice closes the list")
        XCTAssertTrue(app.openModeMenu())
        XCTAssertFalse(app.element("composer.tools").exists, "the chat is in Chat mode")
    }

    func testContextOpensTheSheetFromItsRow() {
        let (app, input) = typing(in: longChat)
        input.typeText("/con")
        XCTAssertTrue(row("context", in: app).waitForExistence(timeout: 5))
        row("context", in: app).tap()
        XCTAssertTrue(app.element("context.heading").waitForExistence(timeout: 10), "the Context sheet opens")
    }
}

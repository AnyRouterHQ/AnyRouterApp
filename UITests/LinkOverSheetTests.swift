import XCTest

@MainActor
final class LinkOverSheetTests: XCTestCase {
    private func open(_ link: String) throws {
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: link)))
    }

    func testALinkAsksBeforeItClosesASheetWithTextAndWaitsWhenTheUserKeepsEditing() throws {
        let app = XCUIApplication.launchedOnDemoData()
        app.buttons["chat.more"].firstMatch.tap()
        // By label: iOS 27 does not pass a menu item's identifier on.
        app.buttons["Instructions for this chat"].firstMatch.tap()
        let editor = app.textViews["chat-instructions.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Answer in German")

        try open("anyrouter://ask?text=Hello")
        let keep = app.alerts.buttons["Keep Editing"]
        XCTAssertTrue(keep.waitForExistence(timeout: 15), "the link asks first")
        keep.tap()
        XCTAssertEqual(editor.value as? String, "Answer in German", "nothing is lost")
        app.buttons["chat-instructions.save"].firstMatch.tap()

        let waiting = app.buttons["visit.open"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "the link waits in a banner")
        waiting.tap()
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(FlowWait.until(10) { input.value as? String == "Hello" }, "and opens from it")
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
    }

    func testALinkThatOpensNothingSaysSo() throws {
        let app = XCUIApplication.launchedOnDemoData()
        try open("anyrouter://ask")
        XCTAssertTrue(app.alerts["Nothing to open"].waitForExistence(timeout: 15))
        app.alerts.buttons["OK"].firstMatch.tap()
    }
}

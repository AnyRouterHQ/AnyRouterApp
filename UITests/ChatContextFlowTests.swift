import XCTest

/// What fills the model's window (… › Context): the parts, a file taken out and put back, and Compact with its Undo.
@MainActor
final class ChatContextFlowTests: XCTestCase {
    private func bringIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 5 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(element.isHittable, "\(element) is reachable in the sheet")
    }

    func testAFileIsTakenOutAndPutBack() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoParts", "YES"])
        let row = app.staticTexts["Reply parts"]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(FlowWait.until(10) { row.isHittable }, "the Reply parts chat can take a tap")
        row.tap()
        XCTAssertTrue(app.openContext(), "More has Context, and it opens the sheet")
        XCTAssertTrue(app.element("context.part.messages").exists, "the messages have a row")
        let files = app.element("context.part.files")
        bringIntoView(files, in: app)
        files.tap()

        let takeOut = app.buttons.matching(identifier: "context.take-out")
        XCTAssertTrue(takeOut.firstMatch.waitForExistence(timeout: 5), "each file can be taken out")
        let name = takeOut.firstMatch.label.replacingOccurrences(of: "Take out ", with: "")
        takeOut.firstMatch.tap()
        let putBack = app.buttons["Put back \(name)"]
        bringIntoView(putBack, in: app)
        putBack.tap()
        XCTAssertTrue(putBack.waitForNonExistence(timeout: 5), "\(name) is read again")
    }

    func testCompactMakesANoteAndUndoDropsIt() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoLongThread", "20"])
        XCTAssertTrue(app.openContext())
        let compact = app.buttons["context.compact"]
        bringIntoView(compact, in: app)
        compact.tap()

        let card = app.element("compaction.card")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the note is in the chat")
        XCTAssertTrue(FlowWait.until(10) { card.isHittable }, "the sheet is gone and the chat shows the note")
        XCTAssertTrue(app.element("compaction.summary").exists, "with its text")
        app.buttons["compaction.undo"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Undo drops the note")
        XCTAssertTrue(app.labelled(containing: "Question 10").exists, "the messages never left the chat")
    }
}

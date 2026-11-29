import XCTest

/// A reply that made an artifact (`-ARDemoArtifacts YES`, the "Tip calculator page" chat) shows it as one card after the
/// answer; a tap opens it full screen and Close returns to the chat.
@MainActor
final class ArtifactViewerTests: XCTestCase {
    private func openArtifactChat() -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoArtifacts", "YES"])
        let row = app.staticTexts["Tip calculator page"]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(FlowWait.until(10) { row.isHittable }, "the artifact chat can take a tap")
        row.tap()
        return app
    }

    func testTheCardOpensTheArtifactAndCloseReturnsToTheChat() {
        let app = openArtifactChat()
        let card = app.buttons["artifact.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the artifact is one card in the reply")
        XCTAssertEqual(card.label, "Tip calculator")
        card.tap()
        XCTAssertTrue(app.navigationBars["Tip calculator"].waitForExistence(timeout: 10), "the viewer opens with the artifact's title")
        app.buttons["artifact.close"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Close returns to the chat")
    }
}

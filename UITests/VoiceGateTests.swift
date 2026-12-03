import XCTest

@MainActor
final class VoiceGateTests: XCTestCase {
    func testTheGateNamesTheModelAndNotNowClosesIt() throws {
        let app = XCUIApplication.launchedOnDemoData()
        let voice = app.buttons["Voice input"]
        XCTAssertTrue(voice.waitForExistence(timeout: 15))
        voice.tap()
        guard app.element("voice-gate.title").waitForExistence(timeout: 5) else {
            throw XCTSkip("No speech model fits this simulator, so the voice button dictates at once")
        }
        XCTAssertTrue(app.element("voice-gate.model").exists, "the gate names the model")
        XCTAssertTrue(app.buttons["voice-gate.download"].exists, "and offers its download")
        let notNow = app.buttons["voice-gate.not-now"]
        XCTAssertTrue(notNow.exists, "and a way out")
        notNow.tap()
        XCTAssertTrue(app.element("voice-gate.title").waitForNonExistence(timeout: 5), "Not now closes the gate")
        XCTAssertTrue(app.element(UITestIDs.composerInput).isHittable, "the chat is back")
    }
}

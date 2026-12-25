import XCTest

/// A first launch opens straight into an empty chat. `-ARDemoOnboarding YES`: signed out, no Apple Intelligence and no
/// downloaded model, so the chat offers the two ways to get one.
@MainActor
final class FirstLaunchTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoOnboarding", "YES"])
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 20), "the app opens in a chat")
        return app
    }

    func testWithNoModelTheChatOffersSignInAndADownload() {
        let app = launch()
        XCTAssertTrue(app.buttons["home.start.sign-in"].waitForExistence(timeout: 10), "the main button signs in")
        let download = app.buttons["home.start.download"]
        XCTAssertTrue(download.exists, "the other one gets a model for this device")
        XCTAssertTrue(download.label.hasPrefix("Download "), "it names the model: \(download.label)")
    }

    func testSignInFromTheChat() {
        let app = launch()
        let signIn = app.buttons["home.start.sign-in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
        signIn.tap()
        XCTAssertTrue(signIn.waitForNonExistence(timeout: 10), "signed in, the button is gone")
        XCTAssertTrue(app.element(UITestIDs.composerInput).exists, "still in the chat")
    }
}

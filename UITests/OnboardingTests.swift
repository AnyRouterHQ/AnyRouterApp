import XCTest

@MainActor
final class OnboardingTests: XCTestCase {
    private func launch() -> XCUIApplication {
        XCUIApplication.launchedOnDemoData(extra: ["-ARDemoOnboarding", "YES"])
    }

    /// The welcome page has one button, Continue; the two ways in are on the page after it.
    private func launchPastWelcome() -> XCUIApplication {
        let app = launch()
        let next = app.buttons["onboarding.continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "the welcome page opens on first launch")
        next.tap()
        return app
    }

    func testTheWelcomePageOffersTwoWaysIn() {
        let app = launchPastWelcome()
        let signIn = app.buttons["onboarding.signIn"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 20), "the welcome page opens on first launch")
        XCTAssertTrue(signIn.label.contains("Sign in with AnyRouter"), "signed out, the main button signs in: \(signIn.label)")
        XCTAssertTrue(app.buttons["onboarding.onDevice"].exists, "a second uses local models only")
        XCTAssertTrue(app.labelled(containing: "AnyRouter").exists, "the page names the app")
    }

    func testUseOnDeviceOnlyOpensTheChat() {
        let app = launchPastWelcome()
        let onDevice = app.buttons["onboarding.onDevice"]
        XCTAssertTrue(onDevice.waitForExistence(timeout: 20))
        onDevice.tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 15), "the chat opens")
        XCTAssertTrue(app.buttons["onboarding.onDevice"].waitForNonExistence(timeout: 10), "the welcome page is gone")
    }

    func testSignInWithAnyRouterSignsInAndOpensTheChat() {
        let app = launchPastWelcome()
        let signIn = app.buttons["onboarding.signIn"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 20))
        signIn.tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 15), "the chat opens")
        XCTAssertTrue(app.buttons["onboarding.signIn"].waitForNonExistence(timeout: 10), "the welcome page is gone")
    }
}

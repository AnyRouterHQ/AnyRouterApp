import XCTest

/// The Artifacts app is a tile inside Apps (the sidebar keeps logo, search, Apps and Recents), and an
/// `https://anyrouter.dev/a/<id>` link in a reply opens in the artifact viewer instead of Safari. Demo data with
/// `-ARDemoArtifacts YES`: two local artifacts and one published artifact that is not on the phone yet.
@MainActor
final class ArtifactsListTests: XCTestCase {
    private func launch() -> XCUIApplication {
        XCUIApplication.launchedOnDemoData(extra: ["-ARDemoArtifacts", "YES"])
    }

    func testTheArtifactsTileListsLocalAndPublishedArtifactsAndOpensOne() {
        let app = launch()
        let apps = app.buttons["sidebar-apps"]
        app.revealSidebar(whenVisible: apps)
        apps.tap()
        let tile = app.buttons["apps-tile-artifacts"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10), "Artifacts is a tile inside Apps")
        tile.tap()
        XCTAssertTrue(app.navigationBars["Artifacts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Tip calculator"].waitForExistence(timeout: 10), "a local artifact is listed")
        XCTAssertTrue(app.staticTexts["Shared demo"].waitForExistence(timeout: 10), "a published artifact from AnyRouter is listed")
        app.staticTexts["Shared demo"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Shared demo page"].waitForExistence(timeout: 20),
                      "a published artifact not on the phone is read from AnyRouter and shown")
        app.buttons["artifact.close"].tap()
        XCTAssertTrue(app.navigationBars["Artifacts"].waitForExistence(timeout: 10))
    }

    func testAnArtifactLinkInAReplyOpensInTheViewer() {
        let app = launch()
        let row = app.staticTexts["Tip calculator page"]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(FlowWait.until(10) { row.isHittable })
        row.tap()
        let link = app.links["the shared demo"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10), "the reply has the artifact link")
        link.tap()
        XCTAssertTrue(app.navigationBars["Shared demo"].waitForExistence(timeout: 20), "the link opens the viewer, not Safari")
        XCTAssertNotEqual(XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").state, .runningForeground)
    }
}

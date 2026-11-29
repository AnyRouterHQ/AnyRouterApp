import XCTest

/// The security core of artifact pages, on the real web view (`-ARDemoArtifacts YES`, the "Sandbox probe" chat). The probe
/// page reads its own data.json, tries to read another artifact's secret file, fetches a web page, and tries to move by
/// script, by window.open and by a meta refresh. It writes what happened into its own text, which these tests read.
/// `-ARDemoSandboxLayer` keeps one layer at a time, so each of the content rules and the Content-Security-Policy is shown
/// to block the web on its own; with neither, the same fetch reaches the web, so "blocked" is not a network failure.
@MainActor
final class ArtifactSandboxTests: XCTestCase {
    private func openProbe(layer: String? = nil) -> XCUIApplication {
        var extra = ["-ARDemoArtifacts", "YES"]
        if let layer { extra += ["-ARDemoSandboxLayer", layer] }
        let app = XCUIApplication.launchedOnDemoData(extra: extra)
        let row = app.staticTexts["Sandbox probe"]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(FlowWait.until(10) { row.isHittable }, "the probe chat can take a tap")
        row.tap()
        let card = app.buttons["artifact.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the probe is a card in the reply")
        card.tap()
        XCTAssertTrue(page(app, "own file: read").waitForExistence(timeout: 20), "the page loads and reads its own data.json")
        return app
    }

    private func page(_ app: XCUIApplication, _ text: String) -> XCUIElement { app.webViews.staticTexts[text] }

    private func waitForResult(_ app: XCUIApplication, _ prefix: String) -> String {
        let result = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label ENDSWITH 'waiting'", prefix)).firstMatch
        _ = result.waitForExistence(timeout: 20)
        return result.exists ? result.label : "\(prefix) no result"
    }

    func testAPageCannotReadAnotherArtifactOrReachTheWeb() {
        let app = openProbe()
        XCTAssertEqual(waitForResult(app, "other artifact:"), "other artifact: blocked")
        XCTAssertEqual(waitForResult(app, "web fetch:"), "web fetch: blocked")
    }

    func testTheContentRulesAloneKeepAPageOffTheWeb() {
        let app = openProbe(layer: "rules")
        XCTAssertEqual(waitForResult(app, "web fetch:"), "web fetch: blocked")
        XCTAssertEqual(waitForResult(app, "other artifact:"), "other artifact: blocked")
    }

    func testTheContentSecurityPolicyAloneKeepsAPageOffTheWeb() {
        let app = openProbe(layer: "csp")
        XCTAssertEqual(waitForResult(app, "web fetch:"), "web fetch: blocked")
        XCTAssertTrue(page(app, "csp: reported").waitForExistence(timeout: 10), "the policy, not the network, refused the load")
    }

    func testWithBothLayersOffTheSameFetchReachesTheWeb() {
        let app = openProbe(layer: "none")
        XCTAssertEqual(waitForResult(app, "web fetch:"), "web fetch: reached", "the probe tells a blocked load from a reached one")
        XCTAssertEqual(waitForResult(app, "other artifact:"), "other artifact: blocked", "the scheme handler alone still refuses")
    }

    func testAPageCannotMoveWithoutATapAndATappedWebLinkOpensSafari() {
        let app = openProbe()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        // The script moves at 1.5 s and 2.5 s and the meta refresh at 1 s; give them time to try.
        sleep(5)
        XCTAssertTrue(page(app, "Sandbox probe").exists, "the probe page is still shown")
        XCTAssertFalse(page(app, "Moved without a tap").exists, "a script cannot move the page inside the artifact")
        XCTAssertNotEqual(safari.state, .runningForeground, "nothing opened Safari without a tap")
        XCTAssertEqual(app.state, .runningForeground)
        app.webViews.links["Open AnyRouter"].tap()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15), "a tapped web link opens in Safari")
    }
}

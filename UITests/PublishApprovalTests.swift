import XCTest

/// `publish_artifact` asks every time, says the page stays private, and a run waiting on it survives a relaunch: after
/// Allow the demo service publishes and the reply has the private link. `-ARDemoPublish YES` makes the demo cloud model ask
/// to publish the demo page (`-ARDemoArtifacts YES`) in its first round.
@MainActor
final class PublishApprovalTests: XCTestCase {
    private let question = "Publish the tip calculator"
    private let card = "tool-approval.inline"

    private func launch(store: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoStore", store, "-ARDemoApproval", "YES", "-ARDemoPublish", "YES",
                               "-ARDemoArtifacts", "YES"]
        app.launch()
        return app
    }

    func testPublishAsksAndAfterARelaunchAllowPublishesPrivately() {
        var app = launch(store: "fresh")
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText(question)
        app.buttons["Send"].tap()
        XCTAssertTrue(app.element(card).waitForExistence(timeout: 15), "publishing waits for the user")
        XCTAssertTrue(app.labelled(containing: "only you can open").exists, "the card says the page stays private")
        app.terminate()

        app = launch(store: "keep")
        let row = app.collectionViews.staticTexts[question]
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(app.element(card).waitForExistence(timeout: 20), "the card is back after the relaunch")
        app.element("\(card).allow-once").tap()
        let reply = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", "Published privately at https://anyrouter.dev/a/demoPublished1")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 15), "the publish ran and the reply has the private link")
        XCTAssertFalse(app.element(card).exists, "the card is gone once answered")
    }
}

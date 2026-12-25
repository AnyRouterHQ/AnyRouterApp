import XCTest

@MainActor
final class AskCloudTests: XCTestCase {
    func testATooLongDeviceReplyOffersACloudModelBehindANotice() {
        let app = XCUIApplication()
        // The 4-message demo thread opens on Apple's model; every reply fails because the model cannot load.
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoLongThread", "4", "-ARDemoFail", "localLoadFailed"]
        app.launch()
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        input.tap()
        input.typeText("One more question")
        app.buttons["Send"].tap()

        let ask = app.buttons["reply-failure.askCloudModel"]
        XCTAssertTrue(ask.waitForExistence(timeout: 30), "a device model that cannot load leads with a cloud model")
        XCTAssertFalse(app.buttons["reply-failure.openSettings"].exists, "Open On-Device Models waits under More")
        ask.tap()

        let confirm = app.buttons["reply.askCloud.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "a notice comes first")
        let notice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "AnyRouter")).firstMatch
        XCTAssertTrue(notice.exists, "the notice says where the chat goes")
        confirm.tap()

        // The cloud reply fails too in this demo, but it is not a device reply, so it offers no cloud model.
        XCTAssertTrue(ask.waitForNonExistence(timeout: 30), "the question went to a cloud model")
        XCTAssertTrue(app.staticTexts["reply-failure"].waitForExistence(timeout: 10))
    }
}

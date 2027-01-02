import XCTest

@MainActor
final class ResumeTests: XCTestCase {
    private func launch(awaySeconds: Int?, newChatAfter delay: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoLongThread", "20"]
            + (awaySeconds.map { ["-ARDemoAwaySeconds", String($0)] } ?? [])
            + (delay.map { ["-settings.newChatDelay", $0] } ?? [])
        app.launch()
        return app
    }

    func testSwitchingAppsAndComingBackKeepsTheOpenChat() {
        let app = launch(awaySeconds: nil)
        let chat = app.descendants(matching: .any)["chat.content"]
        XCTAssertTrue(chat.waitForExistence(timeout: 20), "the thread opens at launch")
        XCUIDevice.shared.press(.home)
        sleep(65)
        app.activate()
        XCTAssertTrue(chat.waitForExistence(timeout: 20), "65 seconds in another app: the same chat is open")
        XCTAssertFalse(app.buttons["home.greeting"].exists, "no new chat")
    }

    func testAColdLaunchWithinTheHourReopensTheThreadByDefault() {
        let app = launch(awaySeconds: 3000)
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20), "50 minutes away: same thread")
    }

    func testAColdLaunchAfterAnHourOpensEverything() {
        let app = launch(awaySeconds: 3600)
        XCTAssertTrue(app.buttons["home.greeting"].waitForExistence(timeout: 20), "an hour away: a new visit")
        XCTAssertEqual(app.buttons["chat.more"].label, "Everything")
        XCTAssertFalse(app.descendants(matching: .any)["chat.content"].exists, "the old thread must not reopen")
    }

    func testAColdLaunchAfterTheChosenDelayOpensANewChat() {
        let first = launch(awaySeconds: nil, newChatAfter: "oneMinute")
        XCTAssertTrue(first.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20), "the thread opens at launch")
        first.terminate()

        let app = launch(awaySeconds: 120, newChatAfter: "oneMinute")
        XCTAssertTrue(app.buttons["home.greeting"].waitForExistence(timeout: 20), "two minutes away with 1 minute chosen: a new chat")
        XCTAssertFalse(app.descendants(matching: .any)["chat.content"].exists, "the old thread must not reopen")
    }

    func testAColdLaunchBeforeTheChosenDelayKeepsTheThread() {
        let app = launch(awaySeconds: 10, newChatAfter: "oneMinute")
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20), "ten seconds away: same thread")
    }
}

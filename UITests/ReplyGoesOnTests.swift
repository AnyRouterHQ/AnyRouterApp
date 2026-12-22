import XCTest

@MainActor
final class ReplyGoesOnTests: XCTestCase {
    private let question = "Tell me a long story"

    func testAReplyGoesOnAfterBackAndCanStillBeStopped() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoStream", "1200@20"]
        app.launch()
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText(question)
        app.buttons["Send"].tap()
        let stop = app.buttons["Stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 15), "the reply is being written")

        let other = app.collectionViews.staticTexts["Dinner with chickpeas"]
        app.revealSidebar(whenVisible: other)
        other.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 10))
        XCTAssertFalse(stop.exists, "the other chat writes nothing")

        let row = app.collectionViews.staticTexts[question]
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the reply is still being written")
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10), "and Stop ends it")
    }
}

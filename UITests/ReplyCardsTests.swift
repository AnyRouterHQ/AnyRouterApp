import XCTest

@MainActor
final class ReplyCardsTests: XCTestCase {
    private func openCardsChat() -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoCards", "YES"])
        let row = app.staticTexts["Four days in Lisbon"]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(FlowWait.until(10) { row.isHittable }, "the chat with cards can take a tap")
        row.tap()
        return app
    }

    private func bringIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 8 { app.swipeDown(); tries += 1 }
        XCTAssertTrue(element.isHittable, "\(element) is reachable in the chat")
    }

    func testAChoiceIsSentWithOneTap() {
        let app = openCardsChat()
        let option = app.element("reply.card.choice").descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Slower train, 9:39")).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10), "the last reply asks with a card")
        option.tap()
        XCTAssertTrue(app.staticTexts["Slower train, 9:39"].waitForExistence(timeout: 10), "the answer is a message")
        XCTAssertTrue(app.staticTexts["A tap answers. You can also type."].waitForNonExistence(timeout: 5), "the card takes no second answer")
    }

    func testATapTicksARowOfAChecklist() {
        let app = openCardsChat()
        let card = app.element("reply.card.checklist")
        let jacket = card.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Light jacket")).firstMatch
        XCTAssertTrue(jacket.waitForExistence(timeout: 10), "the checklist is a card")
        bringIntoView(jacket, in: app)
        XCTAssertTrue(app.staticTexts["1 of 4"].exists, "one row came ticked")
        jacket.tap()
        XCTAssertTrue(app.staticTexts["2 of 4"].waitForExistence(timeout: 5), "a tap ticks the row")
    }
}

import XCTest

@MainActor
final class BotChatTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTheHeaderOfABotsChatNamesTheBotAndOpensItsPage() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.row.demo-agent-news").tap()
        let header = app.element("chat.bot")
        XCTAssertTrue(header.waitForExistence(timeout: 10), "the chat of a bot has the bot in its header")
        XCTAssertTrue(app.words(of: header).contains("Morning news"), "not \(app.words(of: header))")
        XCTAssertTrue(app.element("bot-hello").waitForExistence(timeout: 5), "a chat without messages starts with the bot")
        XCTAssertFalse(app.element("chat.model-title").exists, "the model is not in the header of a bot")
        header.tap()
        XCTAssertTrue(app.element("agent.page").waitForExistence(timeout: 10), "a tap opens the page of the bot")
    }
}

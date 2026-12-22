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

    func testABotsChatIsNotInTheChatsListButSearchFindsIt() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.row.demo-agent-news").tap()
        XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "the chat is made on the first visit")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Bots"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Chats"].tap()
        XCTAssertTrue(app.navigationBars["Chats"].waitForExistence(timeout: 10))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Morning news")).firstMatch
        XCTAssertFalse(row.waitForExistence(timeout: 2), "the Bots tab lists it already")
        app.buttons["sidebar.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search screen opens")
        field.typeText("Morning news")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "search finds the chat of a bot")
        XCTAssertTrue(app.words(of: row).contains("Bot"), "and says whose it is, not \(app.words(of: row))")
        row.tap()
        XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "a result opens the chat")
    }
}

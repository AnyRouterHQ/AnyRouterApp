import XCTest

@MainActor
final class BotChatTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// On iPhone, Bots is a sheet over the chat list.
    private func closeBots(_ app: XCUIApplication) {
        let bar = app.navigationBars["Bots"]
        bar.buttons["Close"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10), "Bots closes")
        XCTAssertTrue(app.navigationBars["Chats"].waitForExistence(timeout: 10))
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

    func testABotsChatOpensAgainFromTheListAndFromTheMenu() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        for visit in 1...2 {
            app.element("agents.row.demo-agent-news").tap()
            XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "visit \(visit) from the list")
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Bots"].waitForExistence(timeout: 5))
        }
        closeBots(app)
        app.openRootMenu()
        let bots = app.buttons["menu.bots"]
        XCTAssertTrue(bots.waitForExistence(timeout: 10), "the menu lists Bots")
        bots.press(forDuration: 1.2)
        let news = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Morning news")).firstMatch
        XCTAssertTrue(news.waitForExistence(timeout: 5), "the list opens over the row")
        news.tap()
        XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "a visit from the menu")
    }

    func testABotsChatIsNotInTheChatsListButSearchFindsIt() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.row.demo-agent-news").tap()
        XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "the chat is made on the first visit")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Bots"].waitForExistence(timeout: 5))
        closeBots(app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Morning news")).firstMatch
        XCTAssertFalse(row.waitForExistence(timeout: 2), "Bots lists it already")
        let field = app.openChatSearch()
        XCTAssertTrue(field.exists, "the list has a search field")
        field.typeText("Morning news")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "search finds the chat of a bot")
        XCTAssertTrue(app.words(of: row).contains("Bot"), "and says whose it is, not \(app.words(of: row))")
        row.tap()
        XCTAssertTrue(app.element("chat.bot").waitForExistence(timeout: 10), "a result opens the chat")
    }
}

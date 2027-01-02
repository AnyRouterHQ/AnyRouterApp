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
        let header = app.element("chat.more")
        XCTAssertTrue(botChatIsOpen(app), "the chat of a bot has the bot in its header, not \(app.words(of: header))")
        XCTAssertTrue(app.element("bot-hello").waitForExistence(timeout: 5), "a chat without messages starts with the bot")
        XCTAssertTrue(app.buttons["Model"].exists, "the model stands beside the bot")
        header.tap()
        let page = app.buttons["Bot Page"]
        XCTAssertTrue(page.waitForExistence(timeout: 5), "the menu of the header leads to the bot")
        page.tap()
        XCTAssertTrue(app.element("agent.page").waitForExistence(timeout: 10), "the page of the bot opens")
    }

    private func botChatIsOpen(_ app: XCUIApplication) -> Bool {
        let header = app.element("chat.more")
        return FlowWait.until(10) { header.exists && header.label.contains("Morning news") }
    }

    func testABotsChatOpensFromBotsAndFromThePanel() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = XCUIApplication.launchedOnDemoData()
        for visit in 1...2 {
            app.showAgents()
            app.element("agents.row.demo-agent-news").tap()
            XCTAssertTrue(botChatIsOpen(app), "visit \(visit) from the list of bots")
            app.revealSidebar(whenVisible: app.buttons["menu.everything"])
            app.buttons["menu.everything"].tap()
            XCTAssertTrue(FlowWait.until { app.element("chat.more").label == "Everything" }, "back to Everything")
        }
        app.openTab("Tasks")
        let row = app.buttons["panel.bot.demo-agent-news"]
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(botChatIsOpen(app), "its row in the panel opens the same chat")
    }

    func testABotsChatIsNotUnderTheChatsButSearchFindsIt() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.row.demo-agent-news").tap()
        XCTAssertTrue(botChatIsOpen(app), "the chat is made on the first visit")
        app.revealSidebar(whenVisible: app.staticTexts["Explain Swift actors"])
        // Only the panel's list: the head of the chat that it covers is in the tree too, with the same name.
        let row = app.collectionViews["chats.list"].buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND NOT identifier BEGINSWITH %@", "Morning news", "panel.bot.")).firstMatch
        XCTAssertFalse(row.exists, "it has its own row above the chats already")
        app.openChatSearch().typeText("Morning news")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "search finds the chat of a bot")
        XCTAssertTrue(app.words(of: row).contains("Bot"), "and says whose it is, not \(app.words(of: row))")
        row.tap()
        XCTAssertTrue(botChatIsOpen(app), "a result opens the chat")
    }
}

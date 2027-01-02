import UIKit
import XCTest

/// The chat list: the channels panel on iPhone, the sidebar column on iPad.
@MainActor
final class SidebarTests: XCTestCase {
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func launch() -> XCUIApplication { .launchedOnDemoData(appearance: "light") }

    func testTabBarHoldsTheRootTabs() throws {
        try XCTSkipUnless(isPhone, "iPad uses the split view")
        let app = launch()
        XCTAssertTrue(app.buttons["topbar.menu"].waitForExistence(timeout: 15), "the chat has the channels button")
        for tab in ["Chat", "Tasks", "Make", "Running"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "the \(tab) tab is in the tab bar")
        }
        app.openTab("Running")
        XCTAssertTrue(app.navigationBars["Running"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("running.list").waitForExistence(timeout: 5), "it lists what runs")
    }

    func testSettingsEntryOpensSettings() {
        let app = launch()
        let entry = app.settingsEntry
        app.revealSidebar(whenVisible: entry)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }

    func testThePanelListsChannelsAndClosesOnThemAndOnTheEdge() throws {
        try XCTSkipUnless(isPhone, "iPad uses the sidebar")
        let app = launch()
        app.revealSidebar(whenVisible: app.buttons["menu.everything"])
        for id in ["panel.bot.demo-agent-news", "menu.new-bot", "menu.bots", "menu.apps", "chats.archived", "menu.settings"] {
            XCTAssertTrue(app.buttons[id].exists, "the panel has \(id)")
        }
        XCTAssertTrue(app.buttons["menu.everything"].isSelected, "the app starts on Everything")
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "the tab bar moves aside with the chat")

        app.buttons["panel.bot.demo-agent-news"].tap()
        XCTAssertTrue(app.buttons["panel.close"].waitForNonExistence(timeout: 5), "a pick closes the panel")
        let header = app.element("chat.more")
        XCTAssertTrue(FlowWait.until { header.label.contains("Morning news") }, "the chat is the bot's, not \(app.words(of: header))")

        app.buttons["topbar.menu"].tap()
        let edge = app.buttons["panel.close"]
        XCTAssertTrue(edge.waitForExistence(timeout: 5))
        sleep(1)
        edge.tap()
        XCTAssertTrue(edge.waitForNonExistence(timeout: 5), "a tap on the chat at the edge closes it too")
        XCTAssertTrue(header.label.contains("Morning news"), "the chat stays")
    }

    func testNewChatCreatesAThreadOnFirstSend() {
        let app = launch()
        let compose = app.buttons["sidebar.compose"]
        app.revealSidebar(whenVisible: compose)
        compose.tap()
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("hello from the sidebar")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["Voice input"].waitForExistence(timeout: 20), "the reply finished")

        // The title starts as the first message and the model may replace it after the reply (D30; demo data writes
        // "This is a demo reply"), so either name proves the chat is listed.
        let row = app.collectionViews.staticTexts.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "hello from the sidebar", "This is a demo reply")).firstMatch
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the new chat is listed")
    }

    func testSearchOpensWithEveryChat() {
        let app = launch()
        XCTAssertTrue(app.openChatSearch().exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Dinner with chickpeas")).firstMatch.waitForExistence(timeout: 5))
    }

    func testRowsAreAtLeast44PointsAndSectionsAreListed() {
        let app = launch()
        let list = app.collectionViews["chats.list"]
        let first = list.staticTexts["Explain Swift actors"], second = list.staticTexts["Switch models in a chat"]
        app.revealSidebar(whenVisible: first)
        app.revealSidebar(whenVisible: second)
        XCTAssertTrue(first.waitForExistence(timeout: 5) && second.exists, "the demo chats are listed")
        XCTAssertGreaterThanOrEqual(second.frame.midY - first.frame.midY, 43, "chat rows are at least 44 pt")
        XCTAssertTrue(list.staticTexts["Trip ideas for Lisbon"].exists && list.staticTexts["Today"].exists, "Pinned and Today are listed")
        let row = list.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Explain Swift actors")).firstMatch
        let spoken = row.value as? String ?? ""
        XCTAssertTrue(spoken.contains("actor protects its own mutable state"), "VoiceOver reads the preview after the title: \(spoken)")
    }

    func testAppsEntryOpensApps() {
        let app = launch()
        let row = app.appsEntry
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10))
    }
}

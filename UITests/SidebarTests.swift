import UIKit
import XCTest

/// The chat list: the Chats tab on iPhone, the sidebar column on iPad.
@MainActor
final class SidebarTests: XCTestCase {
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func launch() -> XCUIApplication { .launchedOnDemoData(appearance: "light") }

    func testTabBarHoldsTheRootTabs() throws {
        try XCTSkipUnless(isPhone, "iPad uses the split view")
        let app = launch()
        let list = app.buttons["sidebar.compose"]
        app.revealSidebar(whenVisible: list)
        for tab in ["Chats", "Bots", "Apps", "Models", "Settings"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "the \(tab) tab is in the tab bar")
        }
        XCTAssertEqual(app.searchFields.count, 0, "the list has no inline search field")
    }

    func testSettingsEntryOpensSettings() {
        let app = launch()
        let entry = app.settingsEntry
        app.revealSidebar(whenVisible: entry)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }

    func testOpeningSettingsFromTheTabLeavesNoSheetOnTop() throws {
        try XCTSkipUnless(isPhone, "the Settings tab is the iPhone path")
        let app = launch()
        let entry = app.settingsEntry
        app.revealSidebar(whenVisible: entry)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.navigationBars.matching(identifier: "Settings").count, 1, "one Settings page, not a sheet over the tab")
        XCTAssertTrue(app.tabBars.buttons["Settings"].isHittable, "the tab bar is still the root")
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

        app.revealSidebar(whenVisible: app.buttons["sidebar.compose"])
        // The title starts as the first message and the model may replace it after the reply (D30; demo data writes
        // "This is a demo reply"), so either name proves the chat is listed.
        let row = app.collectionViews.staticTexts.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", "hello from the sidebar", "This is a demo reply")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the new chat is listed")
    }

    func testSearchOpensWithEveryChat() {
        let app = launch()
        let search = app.buttons["sidebar.search"]
        app.revealSidebar(whenVisible: search)
        XCTAssertGreaterThanOrEqual(search.frame.height, 44, "Search has a 44 pt target")
        XCTAssertGreaterThanOrEqual(search.frame.width, 44, "Search has a 44 pt target")
        search.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Dinner with chickpeas")).firstMatch.waitForExistence(timeout: 5))
    }

    func testRowsAreAtLeast44PointsAndSectionsAreListed() {
        let app = launch()
        let compose = app.buttons["sidebar.compose"]
        app.revealSidebar(whenVisible: compose)

        let list = app.collectionViews.firstMatch
        let first = list.staticTexts["Explain Swift actors"], second = list.staticTexts["Switch models in a chat"]
        XCTAssertTrue(first.waitForExistence(timeout: 5) && second.exists, "the demo chats are listed")
        XCTAssertGreaterThanOrEqual(second.frame.midY - first.frame.midY, 43, "chat rows are at least 44 pt")
        // The Chats tab groups by date; the iPad sidebar lists the newest chats under Recents.
        let header = isPhone ? "Today" : "Recents"
        XCTAssertTrue(list.staticTexts["Trip ideas for Lisbon"].exists && list.staticTexts[header].exists, "Pinned and \(header) are listed")
        // On iPhone the row is a button, on iPad the title is the element.
        let row = isPhone ? list.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Explain Swift actors")).firstMatch : first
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

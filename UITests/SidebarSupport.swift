import UIKit
import XCTest

extension XCUIApplication {
    /// The system's sidebar button in a regular-width window (its label changes with the state, so match the word).
    var sidebarToggle: XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidebar")).firstMatch
    }

    /// Where Apps is opened. iPhone: the root menu. iPad: the sidebar row.
    var appsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? buttons["menu.apps"] : buttons["sidebar-apps"]
    }

    /// Where Settings is opened. iPhone: the account in the top bar. iPad: the account at the bottom of the sidebar.
    var settingsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? buttons["topbar.settings"] : buttons["sidebar.settings"]
    }

    /// Opens the top-left root menu on iPhone. Only the chat list has it, and a launch starts in a chat.
    func openRootMenu() {
        let menu = buttons["topbar.menu"]
        let chats = navigationBars.buttons["Chats"]
        if !menu.waitForExistence(timeout: 3), chats.exists { chats.tap() }
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the root menu is on screen")
        menu.tap()
    }

    /// Whether the thread list is on screen. iPhone: the Chats tab shows the list, with its compose button. iPad: the
    /// column's compose button is on screen.
    var sidebarIsOpen: Bool {
        let window = windows.firstMatch.frame
        let compose = buttons["sidebar.compose"]
        guard compose.exists else { return false }
        let frame = compose.frame
        return !frame.isEmpty && frame.midX > window.minX && frame.midX < window.maxX
    }

    /// Brings the thread list on screen. iPhone: the Back button of the chat. iPad: a column that is open in
    /// landscape and tucked away in portrait, so it may need the toolbar toggle. `visible` is something only the sidebar
    /// shows, or on iPhone a row of the list's root menu; it is awaited once the sidebar reports open.
    /// Only `exists` may be read from it before it is on screen: any other property of a missing element fails the test.
    func revealSidebar(whenVisible visible: XCUIElement) {
        if sidebarIsOpen, visible.exists { return }
        if !sidebarIsOpen {
            if navigationBars.buttons["Chats"].waitForExistence(timeout: 3) {
                navigationBars.buttons["Chats"].tap()
            } else if tabBars.buttons["Chat"].exists, !tabBars.buttons["Chat"].isSelected {
                tabBars.buttons["Chat"].tap()
                if navigationBars.buttons["Chats"].waitForExistence(timeout: 3) {
                    navigationBars.buttons["Chats"].tap()
                }
            } else {
                XCTAssertTrue(sidebarToggle.waitForExistence(timeout: 10), "no way to open the sidebar")
                sidebarToggle.tap()
            }
        }
        let end = Date().addingTimeInterval(5)
        while Date() < end, !sidebarIsOpen { usleep(200_000) }
        XCTAssertTrue(sidebarIsOpen, "the sidebar did not open")
        // iPhone: Apps, Bots and the other areas are rows of the root menu, which only the list's top bar has.
        if !visible.waitForExistence(timeout: 2), buttons["topbar.menu"].exists { openRootMenu() }
        XCTAssertTrue(visible.waitForExistence(timeout: 5), "the sidebar did not show what the test needs")
        sleep(1)
    }

    /// Opens the search of the chat list, a field above the chats on iPhone and iPad.
    @discardableResult
    func openChatSearch() -> XCUIElement {
        let field = searchFields["Search chats"]
        revealSidebar(whenVisible: field)
        field.tap()
        return field
    }
}

import UIKit
import XCTest

extension XCUIApplication {
    /// The system's sidebar button in a regular-width window (its label changes with the state, so match the word).
    var sidebarToggle: XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidebar")).firstMatch
    }

    /// Where Apps is opened. iPhone: the foot of the channels panel. iPad: the sidebar row.
    var appsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? buttons["menu.apps"] : buttons["sidebar-apps"]
    }

    /// Where Settings is opened: the account at the foot of the channels panel (iPhone) or of the sidebar (iPad).
    var settingsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? buttons["menu.settings"] : buttons["sidebar.settings"]
    }

    /// A tab of the compact root.
    func openTab(_ title: String) {
        let tab = tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "the \(title) tab is in the tab bar")
        tab.tap()
    }

    /// Starts a chat from the open one. iPhone: the menu of its name. iPad: the button of its bar.
    func startNewChat() {
        if UIDevice.current.userInterfaceIdiom == .phone {
            buttons["chat.more"].tap()
            // By label: iOS 27 does not pass a menu item's identifier on.
            let item = buttons["New chat"]
            XCTAssertTrue(item.waitForExistence(timeout: 5), "the menu of the chat has New chat")
            item.tap()
        } else {
            buttons["chat.new"].firstMatch.tap()
        }
    }

    /// Whether the chats are on screen, by the compose button of the channels panel (iPhone) or of the sidebar (iPad).
    var sidebarIsOpen: Bool {
        let window = windows.firstMatch.frame
        let compose = buttons["sidebar.compose"]
        guard compose.exists else { return false }
        let frame = compose.frame
        return !frame.isEmpty && frame.midX > window.minX && frame.midX < window.maxX
    }

    /// Brings the chats on screen. iPhone: the menu button of the Chat tab moves the screen aside for the channels panel.
    /// iPad: a column that is open in landscape and tucked away in portrait, so it may need the toolbar toggle. `visible`
    /// is something only the panel or the sidebar shows; it is awaited, and scrolled to, once that is open.
    /// Only `exists` may be read from it before it is on screen: any other property of a missing element fails the test.
    func revealSidebar(whenVisible visible: XCUIElement) {
        if !sidebarIsOpen {
            let chat = tabBars.buttons["Chat"]
            if chat.exists, !chat.isSelected { chat.tap() }
            let menu = buttons["topbar.menu"]
            if menu.waitForExistence(timeout: 3) {
                menu.tap()
            } else if !sidebarIsOpen {
                XCTAssertTrue(sidebarToggle.waitForExistence(timeout: 10), "no way to open the sidebar")
                sidebarToggle.tap()
            }
        }
        let end = Date().addingTimeInterval(5)
        while Date() < end, !sidebarIsOpen { usleep(200_000) }
        XCTAssertTrue(sidebarIsOpen, "the sidebar did not open")
        // It slides in; a tap while it moves lands on the old position.
        sleep(1)
        if buttons["panel.close"].exists { scrollPanel(to: visible) }
        XCTAssertTrue(visible.waitForExistence(timeout: 5), "the sidebar did not show what the test needs")
    }

    /// The chats stand under the bots, and at the largest text sizes the foot does too: the list builds a row only when it
    /// is scrolled to, and a row behind the foot takes no tap.
    private func scrollPanel(to element: XCUIElement) {
        let list = collectionViews["chats.list"]
        _ = element.waitForExistence(timeout: 2)
        for _ in 0..<8 {
            if element.exists, element.isHittable || element.frame.midY < windows.firstMatch.frame.height * 0.6 { return }
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            start.press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            sleep(1)
        }
    }

    /// Opens the search of the channels panel (iPhone) or of the sidebar (iPad).
    @discardableResult
    func openChatSearch() -> XCUIElement {
        let field = searchFields[UIDevice.current.userInterfaceIdiom == .phone ? "Chats, tasks, files, bots" : "Search chats"]
        revealSidebar(whenVisible: field)
        field.tap()
        return field
    }
}

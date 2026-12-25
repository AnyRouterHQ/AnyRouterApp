import UIKit
import XCTest

extension XCUIApplication {
    /// The system's sidebar button in a regular-width window (its label changes with the state, so match the word).
    var sidebarToggle: XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidebar")).firstMatch
    }

    /// Where Apps is opened. iPhone: the Apps tab. iPad: the sidebar row.
    var appsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? tabBars.buttons["Apps"] : buttons["sidebar-apps"]
    }

    /// Where Settings is opened. iPhone: the Settings tab. iPad: the gear in the sidebar.
    var settingsEntry: XCUIElement {
        UIDevice.current.userInterfaceIdiom == .phone ? tabBars.buttons["Settings"] : buttons["sidebar.settings"]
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
    /// shows; it is awaited once the sidebar reports open.
    func revealSidebar(whenVisible visible: XCUIElement) {
        if sidebarIsOpen, visible.exists { return }
        if !sidebarIsOpen {
            if navigationBars.buttons["Chats"].waitForExistence(timeout: 3) {
                navigationBars.buttons["Chats"].tap()
            } else {
                XCTAssertTrue(sidebarToggle.waitForExistence(timeout: 10), "no way to open the sidebar")
                sidebarToggle.tap()
            }
        }
        let end = Date().addingTimeInterval(5)
        while Date() < end, !sidebarIsOpen { usleep(200_000) }
        XCTAssertTrue(sidebarIsOpen, "the sidebar did not open")
        XCTAssertTrue(visible.waitForExistence(timeout: 5), "the sidebar did not show what the test needs")
        sleep(1)
    }

    /// Opens the search of the chat list: the field in the list on iPhone, the search button of the column on iPad.
    @discardableResult
    func openChatSearch() -> XCUIElement {
        let field = searchFields["Search chats"]
        if UIDevice.current.userInterfaceIdiom == .phone {
            revealSidebar(whenVisible: field)
            field.tap()
        } else {
            let button = buttons["sidebar.search"]
            revealSidebar(whenVisible: button)
            button.tap()
        }
        _ = field.waitForExistence(timeout: 10)
        return field
    }
}

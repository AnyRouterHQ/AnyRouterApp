import UIKit
import XCTest

@MainActor
final class ThreadMenuTests: XCTestCase {
    private let title = "Dinner with chickpeas"

    func testLongPressShowsTheMenuAndArchiveMovesTheChatToArchivedChats() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        let row = app.staticTexts[title]
        app.revealSidebar(whenVisible: row)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1.2)

        var above: CGFloat = 0
        for id in ["rename", "share", "pin", "archive", "delete"] {
            let item = app.descendants(matching: .any)["thread.menu.\(id)"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "menu item \(id)")
            XCTAssertGreaterThan(item.frame.minY, above, "\(id) is in its place in the menu")
            above = item.frame.minY
        }
        app.buttons["thread.menu.archive"].tap()
        XCTAssertTrue(XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row).waitUntilFulfilled(), "the chat leaves the list")

        // iPhone: the first row of the list. iPad: the last row of View all.
        if UIDevice.current.userInterfaceIdiom == .pad { app.openChatSearch() }
        let archived = app.descendants(matching: .any)["chats.archived"]
        XCTAssertTrue(archived.waitForExistence(timeout: 10), "Archived chats has a row")
        archived.tap()
        // A row is a button whose label is the title; match the label on any element.
        let archivedRow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(archivedRow.waitForExistence(timeout: 5), "the chat is in Archived chats")
    }
}

private extension XCTNSPredicateExpectation {
    func waitUntilFulfilled(timeout: TimeInterval = 5) -> Bool {
        XCTWaiter().wait(for: [self], timeout: timeout) == .completed
    }
}

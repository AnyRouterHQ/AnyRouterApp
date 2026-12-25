import XCTest

/// The chat's "..." menu beyond Rename (ChatTitleTests): the memory switch for this chat flips, Context is there
/// (ChatContextFlowTests), and Mode sets how the chat answers. A 20-message demo chat opens at launch.
@MainActor
final class ChatMenuTests: XCTestCase {
    func testTheMemorySwitchOfThisChatFlips() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoLongThread", "20"])
        let more = app.buttons["chat.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 20), "the chat's menu is in the bar")
        more.tap()
        // By label: iOS 27 does not pass a menu item's identifier on.
        let memory = app.buttons["Don't use memory in this chat"]
        XCTAssertTrue(memory.waitForExistence(timeout: 5), "the menu has the memory switch for this chat")
        let context = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Context")).firstMatch
        XCTAssertTrue(context.exists, "and Context")
        // A menu row says on or off with its checkmark, the selected trait. Its label and value stay the same.
        XCTAssertFalse(memory.isSelected, "the chat uses memory")
        memory.tap()

        more.tap()
        let after = app.buttons["Don't use memory in this chat"]
        XCTAssertTrue(after.waitForExistence(timeout: 5), "the menu opens again")
        XCTAssertTrue(FlowWait.until(5) { after.isSelected }, "the switch has its checkmark: \(after.debugDescription)")
    }

    func testTheModeMenuSwitchesTheChatBetweenChatAndTask() {
        let app = XCUIApplication.launchedOnDemoData()
        XCTAssertTrue(app.element(UITestIDs.homeGreeting).waitForExistence(timeout: 20))
        XCTAssertFalse(app.segmentedControls.firstMatch.exists, "the start page has no Chat / Task switch")
        XCTAssertTrue(app.openPlusMenu())
        XCTAssertTrue(app.element("composer.tools").exists, "a chat in Task mode has its tools in the + menu")
        app.dismissMenu()
        XCTAssertTrue(app.selectMode("Chat"), "More has Mode")

        XCTAssertTrue(app.openPlusMenu())
        XCTAssertFalse(app.element("composer.tools").exists, "a chat in Chat mode has no tools")
        app.dismissMenu()
        XCTAssertTrue(app.selectMode("Task"))
        XCTAssertTrue(app.openPlusMenu())
        XCTAssertTrue(app.element("composer.tools").exists, "Task brings them back")
    }
}

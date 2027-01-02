import UIKit
import XCTest

@MainActor
final class PadLayoutTests: XCTestCase {
    private let columnCap: CGFloat = 720

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layouts")
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = [], orientation: UIDeviceOrientation) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func sidebarIsVisible(_ app: XCUIApplication) -> Bool {
        let compose = element(app, "sidebar.compose")
        return compose.exists && compose.isHittable
    }

    private func wait(timeout: TimeInterval = 8, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    func testSidebarIsBesideTheChatInLandscapeAndTheToolbarTogglesIt() {
        let app = launch(orientation: .landscapeLeft)
        XCTAssertTrue(element(app, "composer.input").waitForExistence(timeout: 15))
        XCTAssertTrue(wait { sidebarIsVisible(app) }, "landscape shows the sidebar by default")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "the tab bar is the iPhone path")

        XCTAssertTrue(app.sidebarToggle.waitForExistence(timeout: 5))
        app.sidebarToggle.tap()
        XCTAssertTrue(wait { !sidebarIsVisible(app) }, "the toggle hides the sidebar")
        app.sidebarToggle.tap()
        XCTAssertTrue(wait { sidebarIsVisible(app) }, "the toggle shows it again")
    }

    func testSidebarStartsTuckedAwayInPortraitOpensOverTheChatAndClosesOnPick() {
        let app = launch(orientation: .portrait)
        XCTAssertTrue(element(app, "composer.input").waitForExistence(timeout: 15))
        XCTAssertFalse(sidebarIsVisible(app), "portrait starts with the chat alone")

        XCTAssertTrue(app.sidebarToggle.waitForExistence(timeout: 5))
        app.sidebarToggle.tap()
        XCTAssertTrue(wait { sidebarIsVisible(app) })

        app.staticTexts["Explain Swift actors"].tap()
        XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
        XCTAssertTrue(wait { !sidebarIsVisible(app) }, "picking a chat closes the overlay")
    }

    /// The areas are tabs on iPhone. Here they open beside the sidebar, with no sheet to close.
    func testEveryAreaOpensBesideTheSidebarAndAChatComesBack() {
        let app = launch(orientation: .landscapeLeft)
        XCTAssertTrue(element(app, "composer.input").waitForExistence(timeout: 15))
        for (id, title) in [("sidebar-agents", "Bots"), ("sidebar-apps", "Apps"), ("sidebar-artifacts", "Artifacts"), ("sidebar-running", "Running")] {
            let row = app.buttons[id]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(title) is in the sidebar")
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "\(title) opens")
            XCTAssertTrue(sidebarIsVisible(app), "beside the sidebar")
        }
        // A page left open in one area, then another area or a chat. The app once stopped on this.
        app.buttons["sidebar-agents"].tap()
        app.showAgent("demo-agent-news", "Morning news")
        app.buttons["sidebar-tasks"].tap()
        let task = app.buttons["tasks.row.demo-task-lunch"]
        XCTAssertTrue(task.waitForExistence(timeout: 10), "Tasks opens over the page of a bot")
        task.tap()
        XCTAssertTrue(element(app, "task.status").waitForExistence(timeout: 10), "the page of the task opens")
        app.buttons["sidebar-apps"].tap()
        XCTAssertTrue(app.buttons["apps-extract"].waitForExistence(timeout: 10), "Apps opens over the page of a task")
        app.buttons["apps-extract"].tap()
        XCTAssertTrue(app.buttons["extract-run"].waitForExistence(timeout: 10))
        app.staticTexts["Explain Swift actors"].firstMatch.tap()
        XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10), "a chat takes the place of the area")
    }

    /// The fields come only from a run, so they are still there only when the same Extract comes back.
    func testAnOpenExtractSurvivesAPickedChat() {
        let app = launch(["-ARDemoExtract", "document"], orientation: .landscapeLeft)
        let apps = app.buttons["sidebar-apps"]
        XCTAssertTrue(apps.waitForExistence(timeout: 15))
        apps.tap()
        XCTAssertTrue(app.buttons["apps-extract"].waitForExistence(timeout: 10))
        app.buttons["apps-extract"].tap()
        let run = app.buttons["extract-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 10))
        XCTAssertTrue(wait { run.isEnabled }, "the document is there")
        run.tap()
        XCTAssertTrue(app.buttons["extract-field-Merchant"].waitForExistence(timeout: 10), "the result shows")
        // Later rows are below the fold of a short window, and a lazy form has no row in the tree until it is scrolled to.
        let total = app.buttons["extract-field-Total"]
        let bar = app.navigationBars["Extract"]
        app.scrollPage(under: bar, until: total)
        XCTAssertTrue(total.exists, "the fields are read")

        app.staticTexts["Explain Swift actors"].firstMatch.tap()
        XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
        apps.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "Apps comes back on Extract")
        app.scrollPage(under: bar, until: total)
        XCTAssertTrue(total.exists, "with what it had read")
    }

    /// A page left open in an area must not come along: the chat once showed for a moment and a blank page covered it.
    func testAChatPickedOverAnOpenPageIsNotCovered() {
        let app = launch(orientation: .landscapeLeft)
        let pages: [(String, () -> Void)] = [
            ("sidebar-agents", { app.showAgent("demo-agent-news", "Morning news") }),
            ("sidebar-tasks", {
                app.buttons["tasks.row.demo-task-lunch"].tap()
                XCTAssertTrue(app.element("task.status").waitForExistence(timeout: 10), "the page of the task opens")
            }),
            ("sidebar-apps", {
                app.buttons["apps-extract"].tap()
                XCTAssertTrue(app.buttons["extract-run"].waitForExistence(timeout: 10), "Extract opens")
            }),
        ]
        for (area, openPage) in pages {
            XCTAssertTrue(app.buttons[area].waitForExistence(timeout: 15))
            app.buttons[area].tap()
            openPage()
            app.staticTexts["Explain Swift actors"].firstMatch.tap()
            XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10), "the chat opens over \(area)")
            sleep(2)
            XCTAssertTrue(element(app, "composer.input").isHittable, "and stays on top, after \(area)")
            XCTAssertFalse(app.navigationBars.buttons["BackButton"].exists, "with no page to go back from, after \(area)")
        }
    }

    func testCmdFOpensTheSidebarOfAnUprightIPadWithItsSearchField() {
        let app = launch(orientation: .portrait)
        XCTAssertTrue(element(app, "composer.input").waitForExistence(timeout: 15))
        app.typeKey("f", modifierFlags: .command)
        let field = app.searchFields["Search chats"]
        if !field.waitForExistence(timeout: 4) { app.typeKey("f", modifierFlags: .command) }
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the field has focus")
    }

    func testRotationKeepsTheChatAndTheDraft() {
        let app = launch(["-ARDemoLongThread", "8"], orientation: .portrait)
        let input = element(app, "composer.input")
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText("draft text")

        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(element(app, "chat.content").waitForExistence(timeout: 10), "the open chat stays")
            XCTAssertTrue(wait { element(app, "composer.input").value as? String == "draft text" }, "the draft stays")
        }
    }

    func testCompactWidthTakesThePhoneLayout() {
        // Split View and Slide Over cannot be scripted; -ARSizeClass compact gives the app the size class they give it.
        let app = launch(["-ARSizeClass", "compact"], orientation: .landscapeLeft)
        XCTAssertTrue(app.buttons["topbar.menu"].waitForExistence(timeout: 15), "compact width has the channels button")
        XCTAssertTrue(app.buttons["Running"].firstMatch.exists, "the phone's tabs are on screen")
        XCTAssertFalse(app.navigationBars["AnyRouter"].exists, "no split view column")
        let settings = app.buttons["menu.settings"]
        app.revealSidebar(whenVisible: settings)
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8), "Settings opens from the panel")
    }

    func testChatColumnIsCappedAndCentered() {
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let app = launch(["-ARDemoLongThread", "8"], orientation: orientation)
            let content = element(app, "chat.content")
            let detail = element(app, "chat.detail")
            XCTAssertTrue(content.waitForExistence(timeout: 15))
            XCTAssertTrue(detail.exists)
            XCTAssertLessThanOrEqual(content.frame.width, columnCap, "messages stay inside the cap")
            XCTAssertGreaterThan(content.frame.width, 600, "and use the room up to it")
            XCTAssertEqual(content.frame.midX, detail.frame.midX, accuracy: 2, "centered in the chat column")
            XCTAssertLessThanOrEqual(element(app, "composer.input").frame.width, columnCap, "the composer too")
            app.terminate()
        }
    }

    func testModelPickerIsAPopoverUnderThePill() {
        let app = launch(orientation: .landscapeLeft)
        let pill = app.buttons["Model"]
        XCTAssertTrue(pill.waitForExistence(timeout: 15))
        pill.tap()
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5), "a popover, not a sheet")
        XCTAssertTrue(popover.tabsControl.exists)
        XCTAssertLessThan(popover.frame.width, app.windows.firstMatch.frame.width / 2)
        XCTAssertGreaterThanOrEqual(popover.frame.minY, pill.frame.midY, "it hangs below the pill")

        XCTAssertFalse(popover.buttons["Close"].exists, "a popover closes with a tap outside, not a Close button")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        XCTAssertTrue(wait { !app.popovers.firstMatch.exists })
    }

    func testCmdKOpensTheModelPicker() {
        let app = launch(orientation: .landscapeLeft)
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        // A key press right after launch can land before the scene is the key window, so one retry.
        app.typeKey("k", modifierFlags: .command)
        if !app.popovers.firstMatch.waitForExistence(timeout: 4) { app.typeKey("k", modifierFlags: .command) }
        XCTAssertTrue(app.popovers.firstMatch.waitForExistence(timeout: 5), "Cmd K opens the picker")

        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        XCTAssertTrue(wait { !app.popovers.firstMatch.exists })
        app.buttons["sidebar-apps"].tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10))
        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.popovers.firstMatch.waitForExistence(timeout: 8), "over an area it brings the chat back first")
    }

    func testSettingsIsAFormSheetNotFullWidth() {
        let app = launch(orientation: .landscapeLeft)
        let settings = element(app, "sidebar.settings")
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        let bar = app.navigationBars["Settings"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertLessThan(bar.frame.width, app.windows.firstMatch.frame.width * 0.7, "a form-sized sheet")
    }

    func testBrowseModelsOpensInTheSettingsSheet() {
        let app = launch(orientation: .landscapeLeft)
        let pill = app.buttons["Model"]
        XCTAssertTrue(pill.waitForExistence(timeout: 15))
        pill.tap()
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5))
        popover.tabsControl.buttons["On Device"].tap()
        let browse = popover.buttons["Browse models"]
        XCTAssertTrue(browse.waitForExistence(timeout: 5))
        browse.tap()
        let bar = app.navigationBars["On-Device Models"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertLessThan(bar.frame.width, app.windows.firstMatch.frame.width * 0.7, "a form-sized sheet over the chat")
    }

    func testCmdNStartsANewChat() {
        let app = launch(["-ARDemoLongThread", "8"], orientation: .landscapeLeft)
        XCTAssertTrue(element(app, "chat.content").waitForExistence(timeout: 15))
        // A key press right after launch can land before the scene is the key window, so one retry.
        app.typeKey("n", modifierFlags: .command)
        if !element(app, "home.greeting").waitForExistence(timeout: 4) {
            app.typeKey("n", modifierFlags: .command)
        }
        // On failure, say what the window shows instead (verify-ui 46031167020 failed here on iPad Pro only, with no clue).
        let opened = element(app, "home.greeting").waitForExistence(timeout: 6)
        let selected = app.collectionViews.cells.matching(NSPredicate(format: "isSelected == true")).firstMatch
        XCTAssertTrue(opened, "an empty chat opens; instead chat.content=\(element(app, "chat.content").exists), "
            + "selected sidebar row=\(selected.exists ? selected.label : "none"), "
            + "keyboard focus in sidebar=\(app.collectionViews.firstMatch.hasFocus)")
    }
}

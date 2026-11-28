import XCTest

/// Settings > Local Models: the Not available list with its reasons, and the Delete All Models confirmation. Uses demo data.
@MainActor
final class SettingsModelsTests: XCTestCase {
    private func button(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func openLocalModels() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        app.revealSidebar(whenVisible: button(app, "Settings"))
        button(app, "Settings").tap()
        let row = button(app, "Local Models")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.navigationBars["Local Models"].waitForExistence(timeout: 10))
        return app
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !element.isHittable && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(element.isHittable)
    }

    /// The fit estimate is a guess (the operator ran a model it called too big): a size it doubts is listed in Browse like
    /// any other, with a quiet "May not load" line, and there is no Not available list for fit.
    func testATooBigModelIsListedInBrowseWithAQuietLine() {
        let app = openLocalModels()
        let browse = app.buttons["local.browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["local.unavailable"].exists, "the estimate fills no Not available list")
        scrollUntilHittable(browse, in: app)
        browse.tap()
        let search = app.searchFields["Search models"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Qwen3 14B")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Qwen3 14B")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a model the estimate doubts is still listed")
        XCTAssertTrue(row.label.contains("May not load on this"), "it says so quietly: \(row.label)")
    }

    func testVoiceScreenListsTheSystemEnginesAndWhisper() {
        let app = openLocalModels()
        let link = app.buttons["local.voice"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        scrollUntilHittable(link, in: app)
        link.tap()
        XCTAssertTrue(app.navigationBars["Voice"].waitForExistence(timeout: 10))
        let system = app.element("voice.row.stt.system")
        XCTAssertTrue(system.waitForExistence(timeout: 10), "the System row is always there")
        let whisper = app.element("voice.row.stt.whisper-small")
        var tries = 0
        while !whisper.exists && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(whisper.exists)
        let detail = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "MB", "MIT")).firstMatch
        XCTAssertTrue(detail.exists, "size and licence are shown")
    }

    func testStarAndHideACloudModel() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        app.revealSidebar(whenVisible: button(app, "Settings"))
        button(app, "Settings").tap()
        let row = button(app, "AnyRouter Models")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let model = app.buttons["model-row.anyrouter/openai/gpt-5"]
        XCTAssertTrue(model.waitForExistence(timeout: 10))
        model.swipeRight()
        app.buttons["Star"].tap()
        XCTAssertTrue(app.staticTexts["Starred"].waitForExistence(timeout: 5), "a starred model gets its own section")
        let starred = app.buttons["model-row.anyrouter/openai/gpt-5"]
        starred.swipeLeft()
        app.buttons["Hide"].tap()
        XCTAssertTrue(app.buttons["anyrouter.hidden"].waitForExistence(timeout: 5), "a hidden model leaves a way back")
    }

    func testResponseDetailsPreviewFollowsTheSwitch() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        app.revealSidebar(whenVisible: button(app, "Settings"))
        button(app, "Settings").tap()
        let row = button(app, "Responses")
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        row.tap()
        let toggle = app.switches["settings-show-response-details"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let preview = app.descendants(matching: .any)["preview.response-details"]
        tries = 0
        while !preview.exists && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(preview.exists)
        XCTAssertTrue(preview.label.contains("model, cost and speed"), "details are on by default")
        XCTAssertTrue(app.flipSwitch(toggle), "the switch flipped")
        let off = NSPredicate(format: "label CONTAINS %@", "nothing under it")
        expectation(for: off, evaluatedWith: preview)
        waitForExpectations(timeout: 5)
    }

    func testChatInstructionsShowATagInTheHeader() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        let more = app.buttons["chat.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        app.buttons["chat.instructions"].tap()
        let editor = app.textViews["chat-instructions.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Be brief")
        // A toolbar Button(role: .confirm) drops its identifier (verify-ui 46180474547), and the bar's last button did not
        // close the sheet either (46188122456): find it by the system's label, and name every button if that fails.
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "Confirm", "Save"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5),
                      "the sheet's confirm button; buttons: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        let state = "enabled \(save.isEnabled), hittable \(save.isHittable)"
        evidence(app, "instructions-1-before-done")
        save.tap()
        sleep(1)
        evidence(app, "instructions-2-after-done")
        let found = app.staticTexts["chat.instructions-tag"].waitForExistence(timeout: 5)
        // On failure, name what the tree holds that says Instructions (verify-ui 46166828054 saw no tag).
        let seen = found ? [] : app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Instructions")).allElementsBoundByIndex
            .map { "\($0.elementType.rawValue) '\($0.identifier)' \($0.frame)" }
        // Which button the tap took, and every button with its frame: Save was found by label but the sheet stayed open
        // (verify-ui 46194240418), so the label may belong to a keyboard or other button.
        let buttons = found ? [] : app.buttons.allElementsBoundByIndex.map { "'\($0.label)' \($0.frame)" }
        XCTAssertTrue(found, """
            the header says this chat has its own instructions; elements that say Instructions: \(seen); \
            tapped '\(save.label)' (\(state)) at \(save.frame); buttons: \(buttons)
            """)
    }

    func testDeleteAllModelsAsksFirst() {
        let app = openLocalModels()
        // Delete All moved into Storage, the first row of Local Models.
        let storage = app.descendants(matching: .any).matching(identifier: "local.storage").firstMatch
        XCTAssertTrue(storage.waitForExistence(timeout: 10))
        storage.tap()
        XCTAssertTrue(app.navigationBars["Storage"].waitForExistence(timeout: 10))
        let deleteAll = app.element("local.deleteAll")
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 10))
        scrollUntilHittable(deleteAll, in: app)
        deleteAll.tap()
        XCTAssertTrue(app.staticTexts["Delete all models?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Cancel"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Storage"].waitForExistence(timeout: 5), "cancel keeps the screen and the models")
    }

    /// A PNG in the verify-ui evidence (SCREENSHOT_DIR/instructions): whether Done closed the sheet, as the app showed it.
    private func evidence(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("instructions")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

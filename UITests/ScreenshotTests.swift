import XCTest

/// Captures every main screen from demo data (launch argument `-ARDemoData YES`), light and dark.
/// PNGs are attached to the result bundle and, when SCREENSHOT_DIR is set (via TEST_RUNNER_SCREENSHOT_DIR),
/// written to that folder as `<appearance>-<screen>.png`.
@MainActor
final class ScreenshotTests: XCTestCase {
    private enum Appearance: String, CaseIterable { case light, dark }

    /// The App Store set (screenshots.yml app_store=true sets TEST_RUNNER_AR_STORE_SHOTS): light only, and no download in
    /// progress, so the bar for it is not on every screen.
    private static let storeShots = ProcessInfo.processInfo.environment["AR_STORE_SHOTS"] == "1"

    private func forEachAppearance(extra: [String] = [], _ body: (XCUIApplication, Appearance) -> Void) {
        for appearance in Self.storeShots ? [Appearance.light] : Appearance.allCases {
            let app = XCUIApplication()
            let store = Self.storeShots ? ["-ARDemoNoDownload", "YES"] : []
            app.launchArguments = ["-ARDemoData", "YES", "-ARAppearance", appearance.rawValue] + extra + store
            app.launch()
            body(app, appearance)
            app.terminate()
        }
    }

    /// `landscape`: `pngRepresentation` stays in the device's portrait frame (content turned). `image` carries the
    /// orientation, but `pngData()` drops it (run 46027222840 saved the iPad landscape capture turned), so the image is
    /// drawn once to bake the orientation into the pixels.
    private func capture(_ name: String, _ appearance: Appearance, landscape: Bool = false) {
        sleep(1)
        let screenshot = XCUIScreen.main.screenshot()
        let png = landscape ? Self.upright(screenshot.image) : screenshot.pngRepresentation
        let attachment = XCTAttachment(uniformTypeIdentifier: "public.png", name: "\(appearance.rawValue)-\(name)", payload: png)
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(appearance.rawValue)-\(name).png")
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try png.write(to: url)
        } catch {
            XCTFail("Could not write \(url.lastPathComponent): \(error)")
        }
    }

    private static func upright(_ image: UIImage) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in image.draw(at: .zero) }
    }

    /// Menus and sheets animate in; their rows exist before they are drawn, so a capture waits until a row takes taps.
    private func waitUntilHittable(_ element: XCUIElement) {
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: 5), .completed, "\(element) never became tappable")
    }

    private func button(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// iPhone: the channels panel. iPad: a column, open in landscape only.
    private func showSidebar(_ app: XCUIApplication) {
        app.revealSidebar(whenVisible: app.buttons["Settings"].firstMatch)
        logFrames(app)
    }

    /// Frames of the gear, the chat panel, and its + button with the chat list open, written to frames.txt.
    private func logFrames(_ app: XCUIApplication) {
        func frame(_ element: XCUIElement) -> String {
            element.exists ? NSCoder.string(for: element.frame) + (element.isHittable ? " hittable" : " not-hittable") : "missing"
        }
        let text = [
            "window=" + NSCoder.string(for: app.windows.firstMatch.frame),
            "gear=" + frame(app.buttons["Settings"].firstMatch),
            "compose=" + frame(app.buttons["sidebar.compose"]),
            "chatPlus=" + frame(app.buttons["Add"]),
            "chat=" + frame(app.descendants(matching: .any)["chat.detail"]),
        ].joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "frames-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let short = name.split(separator: " ").last.map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "]")) } ?? "test"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("list-open-\(short).png"))
        let url = URL(fileURLWithPath: dir).appendingPathComponent("frames.txt")
        let entry = "[\(name)]\n\(text)\n\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(entry.utf8))
            try? handle.close()
        } else {
            try? Data(entry.utf8).write(to: url)
        }
    }

    private func openChat(_ title: String, _ app: XCUIApplication) {
        let row = app.staticTexts[title]
        app.revealSidebar(whenVisible: row)
        tapRow(row)
    }

    private func open(_ app: XCUIApplication, footer title: String) {
        showSidebar(app)
        tapRow(button(app, containing: title))
    }

    /// Taps a row through the accessibility tree. It must be hittable there, so Switch Control and VoiceOver reach it too.
    private func tapRow(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "row \(element)")
        XCTAssertTrue(element.isHittable, "row is reachable through the accessibility tree: \(element)")
        element.tap()
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while (!element.exists || !element.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(element.isHittable)
    }

    /// A first launch with no model that can answer: the chat with its two ways to get one.
    func testFirstLaunch() {
        forEachAppearance(extra: ["-ARDemoOnboarding", "YES"]) { app, appearance in
            XCTAssertTrue(app.buttons["home.start.sign-in"].waitForExistence(timeout: 15))
            capture("first-launch", appearance)
        }
    }

    /// The chat list with no pinned chat: the Pinned section goes away.
    func testSidebarWithoutPins() {
        forEachAppearance(extra: ["-ARDemoLongThread", "8", "-ARDemoNoPins", "YES"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20))
            showSidebar(app)
            XCTAssertFalse(app.staticTexts["Pinned"].exists, "no Pinned section without pinned chats")
            capture("sidebar-no-pins", appearance)
        }
    }

    /// The rename alert opened from the chat's "..." menu, then the sidebar. Demo chats keep the titles they were made with;
    /// a generated title needs a model, which the simulator run does not have.
    func testRenameChatAlertAndSidebar() {
        forEachAppearance(extra: ["-ARDemoLongThread", "8"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20))
            app.buttons["chat.more"].tap()
            XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
            app.buttons["Rename"].tap()
            XCTAssertTrue(app.alerts["Rename chat"].waitForExistence(timeout: 5))
            capture("rename-alert", appearance)
            app.alerts["Rename chat"].buttons["Cancel"].tap()
            showSidebar(app)
            capture("sidebar-titles", appearance)
        }
    }

    func testEmptyChat() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            // Nothing is copied in a demo run. The demo model takes tools, so the launcher follows the Task switch and lists
            // the task starters; the picture shows whichever rows the mode offers.
            XCTAssertFalse(app.waitForStarterIDs(timeout: 10).isEmpty, "an empty clipboard offers the starters")
            capture("empty-chat", appearance)
        }
    }

    /// A starter row prefills the field with its full prompt to edit; it never sends.
    func testStarterPrefillsTheComposer() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let card = app.descendants(matching: .any)["composer.suggestion.preset.spanish-week"]
            XCTAssertTrue(card.waitForExistence(timeout: 5), "Learn Spanish is a starter")
            card.tap()
            let input = app.descendants(matching: .any)["composer.input"]
            let filled = NSPredicate(format: "value BEGINSWITH %@", "I want to learn Spanish.")
            let prefilled = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: filled, object: input)], timeout: 5)
            XCTAssertEqual(prefilled, .completed, "the field holds the full prompt")
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].exists, "nothing was sent: the chat is still empty")
            capture("composer-starter-prefilled", appearance)
        }
    }

    /// The row above the composer when text was copied (the "Copied text" chip, then cards that act on the copy), and after
    /// the chip is tapped (text presets for what was pasted). `-ARDemoClipboard` makes the app offer the row; the runner puts the
    /// text on the system pasteboard. Reading it in code may ask "Allow Paste" once.
    func testComposerSuggestions() {
        let sample = "Hi team, can you send me the revised budget by Friday? I need to review it before the meeting, thanks."
        UIPasteboard.general.string = sample
        forEachAppearance(extra: ["-ARDemoClipboard", "YES"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let fix = app.descendants(matching: .any)["composer.suggestion.preset.fix-english"]
            XCTAssertTrue(fix.waitForExistence(timeout: 10), "copied text turns the cards into actions on it")
            XCTAssertFalse(app.descendants(matching: .any)["composer.suggestion.clipboard"].exists,
                           "on an empty chat the cards carry the copy; no chip of its own")
            XCTAssertFalse(app.descendants(matching: .any)["composer.suggestion.hide"].exists, "More is the one trailing control")
            XCTAssertTrue(app.descendants(matching: .any)["composer.suggestion.more"].exists, "More ends the row")
            capture("composer-clipboard", appearance)
            // Paste from the field's edit menu: the row turns into the text presets for what was pasted.
            let input = app.descendants(matching: .any)["composer.input"]
            input.tap()
            input.press(forDuration: 1.2)
            let pasteItem = app.menuItems["Paste"]
            XCTAssertTrue(pasteItem.waitForExistence(timeout: 5), "the field's edit menu offers Paste")
            pasteItem.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            XCTAssertTrue(app.descendants(matching: .any)["composer.suggestions"].waitForExistence(timeout: 5))
            sleep(1)
            capture("composer-after-paste", appearance)
        }
    }

    /// The voice button on a phone with no speech model downloaded: the Voice Mode cover naming the model with its real size,
    /// then the picker for another model open.
    func testVoiceModeGate() throws {
        var offered = true
        forEachAppearance { app, appearance in
            let voice = app.buttons["Voice input"]
            XCTAssertTrue(voice.waitForExistence(timeout: 15))
            voice.tap()
            guard app.descendants(matching: .any)["voice-gate.title"].waitForExistence(timeout: 5) else {
                offered = false
                return
            }
            capture("voice-mode-gate", appearance)
            XCTAssertTrue(app.descendants(matching: .any)["voice-gate.model"].exists, "the gate names the model")
            let choose = app.buttons["voice-gate.choose"]
            XCTAssertTrue(choose.waitForExistence(timeout: 5), "a phone that fits more than one speech model can pick another")
            choose.tap()
            let recommended = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Recommended")).firstMatch
            XCTAssertTrue(recommended.waitForExistence(timeout: 5), "the picker marks this device's model")
            capture("voice-mode-gate-picker", appearance)
        }
        if !offered { throw XCTSkip("No speech model fits this simulator, so the voice button dictates at once") }
    }

    /// The More menu on the empty chat: the phone use cases under "On this device", then the presets.
    func testComposerMoreMenu() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let more = app.element(UITestIDs.suggestionMore)
            XCTAssertTrue(more.waitForExistence(timeout: 10), "the More menu ends the row")
            // More is the list's last row (screenshots 46214512144 had a circle floating over a card).
            XCTAssertTrue(more.isHittable, "More is in view")
            XCTAssertGreaterThanOrEqual(more.frame.width, 44, "More is at least 44 pt wide")
            XCTAssertGreaterThanOrEqual(more.frame.height, 44, "More is at least 44 pt tall")
            more.tap()
            // The menu lists every preset, so it scrolls and its rows are drawn lazily: swipe it until Edit Presets shows.
            let edit = app.menuRow(UITestIDs.suggestionEdit)
            for direction in 0..<8 where !edit.exists {
                let menu = app.menus.firstMatch
                let surface = menu.exists ? menu : app
                if direction < 4 { surface.swipeUp() } else { surface.swipeDown() }
            }
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "Edit Presets is in the More menu (after scrolling it)")
            capture("composer-more-menu", appearance)
        }
    }

    /// The + menu: Photos, Camera, Files, Tools, More. Then its Tools submenu and the "On this device" switches.
    func testPlusMenu() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            app.buttons["Add"].tap()
            XCTAssertTrue(app.menuRow("composer.add-camera").waitForExistence(timeout: 5))
            capture("plus-menu", appearance)
            let tools = app.menuRow("composer.tools")
            guard tools.exists else { return XCTFail("a chat in Task mode has Tools in the + menu") }
            tools.tap()
            waitUntilHittable(app.menuRow("composer.tool-group.device"))
            capture("plus-menu-tools", appearance)
            let device = app.menuRow("composer.tool-group.device")
            XCTAssertTrue(device.waitForExistence(timeout: 5))
            device.tap()
            XCTAssertTrue(app.menuRow("composer.tool-source.device").waitForExistence(timeout: 5))
            waitUntilHittable(app.menuRow("composer.tool-source.device"))
            capture("plus-menu-tools-device", appearance)
        }
    }

    /// The Mode menu of a chat (… › Mode).
    func testModeMenu() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            XCTAssertTrue(app.openModeMenu(), "the demo model takes tools, so More has Mode")
            capture("mode-menu", appearance)
        }
    }

    /// "/", the Context sheet, and the note that Compact leaves in the chat.
    func testChatContext() {
        forEachAppearance(extra: ["-ARDemoLongThread", "20"]) { app, appearance in
            let input = app.descendants(matching: .any)["composer.input"]
            XCTAssertTrue(input.waitForExistence(timeout: 15))
            input.tap()
            input.typeText("/")
            let command = app.buttons["mention.command/context"]
            XCTAssertTrue(command.waitForExistence(timeout: 5))
            waitUntilHittable(command)
            capture("slash-commands", appearance)
            command.tap()
            XCTAssertTrue(app.descendants(matching: .any)["context.heading"].waitForExistence(timeout: 10))
            let compact = app.buttons["context.compact"]
            waitUntilHittable(app.descendants(matching: .any)["context.part.messages"])
            capture("context-sheet", appearance)
            if !compact.exists || !compact.isHittable { app.swipeUp() }
            compact.tap()
            let card = app.descendants(matching: .any)["compaction.card"]
            XCTAssertTrue(card.waitForExistence(timeout: 20))
            waitUntilHittable(card)
            capture("compaction-card", appearance)
        }
    }

    /// The @ list: every plugin with its icon and On or Off, then presets and files.
    func testMentionPanel() {
        forEachAppearance { app, appearance in
            let input = app.descendants(matching: .any)["composer.input"]
            XCTAssertTrue(input.waitForExistence(timeout: 15))
            input.tap()
            input.typeText("@")
            XCTAssertTrue(app.descendants(matching: .any)["mention.panel"].waitForExistence(timeout: 5), "the @ list opens")
            // Audit #3: the field and its button once sat half under the keyboard with the list open.
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists {
                XCTAssertLessThanOrEqual(input.frame.maxY, keyboard.frame.minY + 1, "the field stays above the keyboard")
                XCTAssertLessThanOrEqual(app.buttons["composer.action"].frame.maxY, keyboard.frame.minY + 1)
            }
            capture("composer-mention-panel", appearance)
        }
    }

    func testThreadMenu() {
        forEachAppearance { app, appearance in
            let row = app.staticTexts["Dinner with chickpeas"]
            app.revealSidebar(whenVisible: row)
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.press(forDuration: 1.2)
            let archive = app.buttons["thread.menu.archive"]
            XCTAssertTrue(archive.waitForExistence(timeout: 5))
            waitUntilHittable(archive)
            capture("thread-menu", appearance)
        }
    }

    /// The start of the app: Everything with the field, then each other tab. iPad: the same areas beside the sidebar.
    func testRootTabs() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            capture("everything", appearance)
            let isPhone = UIDevice.current.userInterfaceIdiom == .phone
            for (tab, row) in [("Tasks", "sidebar-tasks"), ("Make", "sidebar-artifacts"), ("Running", "sidebar-running")] {
                if isPhone {
                    app.openTab(tab)
                } else {
                    app.revealSidebar(whenVisible: app.buttons[row])
                    app.buttons[row].tap()
                }
                sleep(1)
                capture("tab-\(tab.lowercased())", appearance)
            }
        }
    }

    /// The chat of a bot before and after its first message, in the bot's tint, and the menu of its name.
    func testBotChat() {
        forEachAppearance { app, appearance in
            app.showAgents()
            app.element("agents.row.demo-agent-news").tap()
            XCTAssertTrue(app.element("bot-hello").waitForExistence(timeout: 10))
            capture("bot-chat-empty", appearance)
            let input = app.element(UITestIDs.composerInput)
            input.tap()
            input.typeText("What is new today?")
            app.buttons["Send"].tap()
            XCTAssertTrue(app.buttons["reply.more"].firstMatch.waitForExistence(timeout: 20))
            capture("bot-chat", appearance)
            app.buttons["chat.more"].tap()
            waitUntilHittable(app.buttons["Bot Page"])
            capture("bot-chat-menu", appearance)
        }
    }

    /// The chat of a bot that waits for an answer, whose face has a mark also in the bar.
    func testWaitingBotChat() {
        forEachAppearance { app, appearance in
            app.showAgents()
            app.element("agents.row.demo-agent-trip").tap()
            XCTAssertTrue(app.buttons["chat.more"].waitForExistence(timeout: 10))
            sleep(1)
            capture("waiting-bot-chat", appearance)
        }
    }

    func testThreadList() {
        forEachAppearance { app, appearance in
            showSidebar(app)
            capture("thread-list", appearance)
            // On iPhone the chats stand under the bots.
            app.revealSidebar(whenVisible: app.staticTexts["Explain Swift actors"])
            capture("thread-list-chats", appearance)
        }
    }

    /// iPad only: the split view in landscape, sidebar open next to the chat.
    func testPadSplitLandscape() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            sleep(1)
            capture("pad-split-landscape", appearance, landscape: true)
        }
        XCUIDevice.shared.orientation = .portrait
    }

    func testChatWithMarkdown() {
        forEachAppearance { app, appearance in
            openChat("Explain Swift actors", app)
            XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
            capture("chat-markdown", appearance)
        }
    }

    /// A chat given its own instructions from its menu: the line under its name says so.
    func testChatInstructionsTag() {
        forEachAppearance { app, appearance in
            let more = app.buttons["chat.more"]
            XCTAssertTrue(more.waitForExistence(timeout: 15))
            more.tap()
            app.buttons["Instructions for this chat"].tap()
            let editor = app.textViews["chat-instructions.editor"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            editor.tap()
            editor.typeText("Be brief")
            // A toolbar Button(role: .confirm) drops its identifier (verify-ui 46180474547): its system label.
            app.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "Confirm", "Save"])).firstMatch.tap()
            // The first run captured the sheet still closing (screenshots 46180471127).
            XCTAssertTrue(editor.waitForNonExistence(timeout: 5), "the sheet closes on Save")
            capture("chat-instructions-tag", appearance)
        }
    }

    /// One reply with its parts: the reasoning row, the tool line, the answer, a photo and a file card, and the footer.
    /// The photo opens full screen and a double tap zooms it; the reasoning row opens to its text.
    func testReplyParts() {
        forEachAppearance(extra: ["-ARDemoParts", "YES"]) { app, appearance in
            openChat("Reply parts", app)
            let reasoning = app.buttons["reply.activity"].firstMatch
            XCTAssertTrue(reasoning.waitForExistence(timeout: 10), "the reasoning row is there")
            XCTAssertTrue(reasoning.label.contains("· 12s"), "it says how long the work took: \(reasoning.label)")
            let photo = app.buttons["attachment.diagram.jpg"].firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 10), "the photo sits under the answer")
            XCTAssertTrue(app.buttons["attachment.Actors.pdf"].firstMatch.exists, "and so does the file card")
            capture("reply-parts", appearance)

            // The photo tile can sit under the composer when the thread opens; scroll it up so the tap lands on it.
            var lifts = 0
            while !photo.isHittable && lifts < 6 { app.swipeUp(); lifts += 1 }
            photo.tap()
            let viewer = app.descendants(matching: .any)["image-viewer.image"]
            XCTAssertTrue(viewer.waitForExistence(timeout: 10), "a tap on the photo opens the viewer")
            capture("image-viewer", appearance)
            viewer.doubleTap()
            sleep(1)
            capture("image-viewer-zoomed", appearance)
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(reasoning.waitForExistence(timeout: 10), "the viewer closes back to the chat")

            // The lift above can push the reasoning row off the top; bring it back before the tap.
            var drops = 0
            while !reasoning.isHittable && drops < 6 { app.swipeDown(); drops += 1 }
            reasoning.tap()
            XCTAssertTrue(app.descendants(matching: .any)["reasoning.text"].firstMatch.waitForExistence(timeout: 5))
            capture("reply-parts-reasoning-open", appearance)

            let subagent = app.buttons["subagent.card"].firstMatch
            XCTAssertTrue(subagent.waitForExistence(timeout: 5), "the subagent is one collapsed line")
            XCTAssertTrue(subagent.label.contains("Subagent · Research · 4 steps"), "its heading: \(subagent.label)")
            subagent.tap()
            capture("reply-parts-subagent-open", appearance)

            // The folded part of the chat is above: the divider, then the summary it stands for.
            let divider = app.buttons["compaction.divider"].firstMatch
            var tries = 0
            while !(divider.exists && divider.isHittable) && tries < 6 {
                app.swipeDown()
                tries += 1
            }
            XCTAssertTrue(divider.exists, "the divider between the folded messages and the rest")
            divider.tap()
            XCTAssertTrue(app.descendants(matching: .any)["compaction.summary"].firstMatch.waitForExistence(timeout: 5))
            capture("reply-parts-compaction", appearance)
        }
    }

    /// A chat with one card of each kind, from its end to its start.
    func testReplyCards() {
        forEachAppearance(extra: ["-ARDemoCards", "YES"]) { app, appearance in
            openChat("Four days in Lisbon", app)
            XCTAssertTrue(app.descendants(matching: .any)["reply.card.choice"].waitForExistence(timeout: 10), "the last reply is a card")
            for page in 1...6 {
                capture("reply-cards-\(page)", appearance)
                app.swipeDown()
            }
        }
    }

    /// The same chat at the largest text size. A test of its own: together the two ran past the time one test may take.
    func testReplyCardsLargestText() {
        let size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        forEachAppearance(extra: ["-ARDemoCards", "YES"] + size) { app, appearance in
            app.revealSidebar(whenVisible: app.staticTexts["Four days in Lisbon"])
            tapRow(app.staticTexts["Four days in Lisbon"])
            XCTAssertTrue(app.descendants(matching: .any)["reply.card.choice"].waitForExistence(timeout: 10), "the last reply is a card")
            for page in 1...4 {
                capture("reply-cards-largest-\(page)", appearance)
                app.swipeDown()
            }
        }
    }

    /// A markdown reply that cites pages: the footer row with its favicon chain and "5 sources", then the list behind it.
    func testReplyWithSources() {
        forEachAppearance(extra: ["-ARDemoSources", "YES"]) { app, appearance in
            openChat("Swift actors with sources", app)
            XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
            let sources = app.buttons["reply.sources"].firstMatch
            XCTAssertTrue(sources.waitForExistence(timeout: 5))
            XCTAssertEqual(sources.label, "5 sources", "six results, one of them the same page twice")
            capture("reply-sources", appearance)
            app.buttons["reply.more"].firstMatch.tap()
            let share = app.descendants(matching: .any)["reply.share"]
            XCTAssertTrue(share.waitForExistence(timeout: 5), "Share is in the reply's menu")
            waitUntilHittable(share)
            capture("reply-menu", appearance)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            XCTAssertTrue(share.waitForNonExistence(timeout: 5), "a tap outside closes the menu")
            sources.tap()
            XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
            let first = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "docs.example.com")).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 5), "the list names each page and its host")
            capture("sources-sheet", appearance)
        }
    }

    /// Settings, Responses: the text size slider, the font picker and the live preview; then the same
    /// markdown reply at the largest step in the serif font.
    func testReplyTextSettings() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            app.openChatSettings()
            let row = button(app, containing: "Responses")
            scrollTo(row, in: app)
            row.tap()
            let slider = app.sliders["settings-reply-text-size"]
            XCTAssertTrue(slider.waitForExistence(timeout: 10))
            scrollTo(slider, in: app)
            // A form sheet on iPad is short: the preview is a lazy row below the slider, so scroll until it is built.
            let preview = app.descendants(matching: .any)["preview.reply-text"]
            var swipes = 0
            while !preview.exists && swipes < 4 { app.swipeUp(); swipes += 1 }
            XCTAssertTrue(preview.exists, "the preview sits under the font picker")
            capture("reply-text-settings", appearance)
        }
        forEachAppearance(extra: ["-ARReplyTextStep", "3", "-ARReplyFont", "serif"]) { app, appearance in
            openChat("Explain Swift actors", app)
            XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
            capture("chat-markdown-large-serif", appearance)
        }
    }

    func testResponseDetailsAndSwitchNote() {
        forEachAppearance { app, appearance in
            openChat("Switch models in a chat", app)
            XCTAssertTrue(app.staticTexts["chat.event.model"].waitForExistence(timeout: 10), "the switch note sits between the replies")
            // A free cloud reply, a paid one and a local one, each with its own footer.
            let menus = app.buttons.matching(identifier: "reply.more")
            XCTAssertTrue(FlowWait.until(5) { menus.count == 3 }, "each of the three replies has its menu, found \(menus.count)")
            capture("response-footer", appearance)
            menus.element(boundBy: 1).tap()
            let details = app.descendants(matching: .any)["response-details"]
            XCTAssertTrue(details.waitForExistence(timeout: 5), "the menu offers the details")
            waitUntilHittable(details)
            details.tap()
            XCTAssertTrue(app.buttons["reply.details.copy-all"].waitForExistence(timeout: 5), "the details sheet opens")
            capture("response-details", appearance)
            // Request ID is the last section of a lazy list in a half-height sheet: it is built once scrolled to.
            let list = app.descendants(matching: .any)["reply.details"]
            let requestID = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "req_demo02", "req_demo02")).firstMatch
            var swipes = 0
            while !requestID.exists && swipes < 4 { list.swipeUp(); swipes += 1 }
            XCTAssertTrue(requestID.exists, "the details end with the request ID")
        }
    }

    func testModelPickerFilters() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            app.buttons["Model"].tap()
            let tabs = app.tabsControl
            XCTAssertTrue(tabs.waitForExistence(timeout: 5))
            tabs.buttons["Cloud"].tap()
            XCTAssertTrue(app.buttons["model-filter"].waitForExistence(timeout: 5))
            app.buttons["model-filter"].tap()
            XCTAssertTrue(app.switches["filter-free-only"].waitForExistence(timeout: 5))
            capture("model-filters", appearance)
            // A tap at the switch row's center lands on the label; tap the switch itself.
            app.switches["filter-free-only"].coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            app.buttons["Done"].tap()
            capture("model-picker-free", appearance)
        }
    }

    /// A reply that failed: the sentence, Retry, then the raw text behind Details.
    func testFailedReply() {
        forEachAppearance(extra: ["-ARDemoFail", "rateLimited"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            field.tap()
            field.typeText("Plan a weekend in Porto")
            app.buttons["Send"].tap()
            let failure = app.staticTexts["reply-failure"]
            XCTAssertTrue(failure.waitForExistence(timeout: 10))
            app.swipeDown()
            capture("failed-reply", appearance)
            app.buttons["Details"].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["reply-failure.detail"].waitForExistence(timeout: 5))
            capture("failed-reply-details", appearance)
        }
    }

    /// A failed reply: the sentence, one action, More, then the raw text behind Details.
    private func captureReplyFailure(_ name: String, extra: [String]) {
        forEachAppearance(extra: extra) { app, appearance in
            let input = app.element(UITestIDs.composerInput)
            XCTAssertTrue(input.waitForExistence(timeout: 20))
            input.tap()
            input.typeText("Plan a weekend in Porto")
            app.buttons["Send"].tap()
            XCTAssertTrue(app.staticTexts["reply-failure"].waitForExistence(timeout: 30))
            capture(name, appearance)
            app.buttons["Details"].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["reply-failure.detail"].waitForExistence(timeout: 5))
            capture("\(name)-details", appearance)
        }
    }

    /// The model on this device could not load: Ask a cloud model leads.
    func testReplyFailureLocal() {
        captureReplyFailure("reply-failure-local", extra: ["-ARDemoLongThread", "4", "-ARDemoFail", "localLoadFailed"])
    }

    /// The model is busy: Retry.
    func testReplyFailureBusy() {
        captureReplyFailure("reply-failure-busy", extra: ["-ARDemoFail", "rateLimited"])
    }

    /// No connection: Retry.
    func testReplyFailureOffline() {
        captureReplyFailure("reply-failure-offline", extra: ["-ARDemoFail", "offline"])
    }

    /// A reply streams and two messages wait above the composer.
    func testQueuedMessages() {
        forEachAppearance(extra: ["-ARDemoStream", "1000@20"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            field.tap()
            field.typeText("Plan a weekend in Porto")
            app.buttons["composer.action"].tap()
            XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10))
            for text in ["Add a day trip to Douro", "Keep it under 300 euros"] {
                field.tap()
                field.typeText(text)
                app.buttons["composer.action"].tap()
            }
            XCTAssertTrue(app.descendants(matching: .any)["chat.queue.row"].waitForExistence(timeout: 5))
            capture("queued-messages", appearance)
        }
    }

    func testComposerWithText() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 15))
            let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            field.tap()
            field.typeText("Write a haiku about routers")
            capture("composer-text", appearance)
        }
    }

    /// The picker at its medium height, On Device and Cloud: the last row on the device must not sit under anything (operator's device).
    func testModelPickerMedium() {
        forEachAppearance(extra: ["-ARDemoPickerMedium", "YES"]) { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            app.buttons["Model"].tap()
            let tabs = app.tabsControl
            XCTAssertTrue(tabs.waitForExistence(timeout: 5))
            let local = tabs.buttons["On Device"]
            for _ in 0..<3 where !local.isSelected {
                local.tap()
                sleep(1)
            }
            XCTAssertTrue(app.buttons["model-picker.browse"].waitForExistence(timeout: 5))
            capture("model-picker-on-device-medium", appearance)
            tabs.buttons["Cloud"].tap()
            sleep(1)
            capture("model-picker-medium", appearance)
        }
    }

    func testModelPicker() {
        forEachAppearance { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            app.buttons["Model"].tap()
            let tabs = app.tabsControl
            XCTAssertTrue(tabs.waitForExistence(timeout: 5))
            // The sheet opens on the tab of the current model (Cloud in demo data), so switch before the capture.
            // Both tabs' rows can sit in the tree, so wait for the segment itself to be selected, not for a row.
            let local = tabs.buttons["On Device"]
            for _ in 0..<3 where !local.isSelected {
                local.tap()
                sleep(1)
            }
            XCTAssertTrue(local.isSelected, "the On Device segment is selected before the capture")
            XCTAssertTrue(app.buttons["model-picker.browse"].waitForExistence(timeout: 5))
            capture("model-picker-on-device", appearance)
            tabs.buttons["Cloud"].tap()
            XCTAssertTrue(app.buttons["model-row.anyrouter/anthropic/claude-sonnet-4-6"].waitForExistence(timeout: 5))
            capture("model-picker", appearance)
        }
    }

    /// Every scope with the Not available list open, signed in and signed out, light and dark.
    private func availabilityShots(signedOut: Bool) {
        let name = signedOut ? "signed-out" : "signed-in"
        forEachAppearance(extra: signedOut ? ["-ARDemoSignedOut", "YES"] : []) { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            app.buttons["Model"].tap()
            let tabs = app.tabsControl
            XCTAssertTrue(tabs.waitForExistence(timeout: 5))
            for tab in ["On Device", "Cloud"] {
                let segment = tabs.buttons[tab]
                for _ in 0..<3 where !segment.isSelected {
                    segment.tap()
                    sleep(1)
                }
                let row = app.buttons["model-picker.not-available"]
                // iOS 27 makes the row only when it comes near the screen.
                for _ in 0..<8 where !row.exists { app.swipeUp() }
                // The models on the device list only real blockers (MLX in the Simulator), often none.
                guard row.waitForExistence(timeout: 10) else {
                    XCTAssertNotEqual(tab, "Cloud", "\(tab) has a Not available row")
                    continue
                }
                // Under the Cloud list it sits below the fold (screenshots 46180471127).
                scrollTo(row, in: app)
                row.tap()
                XCTAssertTrue(app.otherElements["model-picker.not-available-list"].waitForExistence(timeout: 5)
                    || app.collectionViews["model-picker.not-available-list"].waitForExistence(timeout: 5))
                capture("model-picker-availability-\(name)-\(tab.lowercased())", appearance)
                app.navigationBars.buttons.firstMatch.tap()
            }
        }
    }

    func testModelPickerAvailabilitySignedIn() { availabilityShots(signedOut: false) }

    func testModelPickerAvailabilitySignedOut() { availabilityShots(signedOut: true) }

    /// Opens the picker on one of its scopes.
    private func openPicker(_ app: XCUIApplication, on scope: String) {
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15), "the Model button is in the chat header")
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5), "the model picker's segmented control is up")
        let segment = tabs.buttons[scope]
        for _ in 0..<3 where !segment.isSelected {
            segment.tap()
            sleep(1)
        }
        XCTAssertTrue(segment.isSelected, "the \(scope) segment is selected before the capture")
    }

    /// The largest accessibility text size: does the home greeting, the chat header's model name and the picker's section
    /// header grow? The audit calls their Dynamic Type "partially unsupported" though they use text styles (verify-ui
    /// 46175057758), so the PNGs settle what a reader sees.
    func testLargestTextSize() {
        forEachAppearance(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]) { app, appearance in
            XCTAssertTrue(app.element(UITestIDs.homeGreeting).waitForExistence(timeout: 15),
                          "the home greeting is on screen at the largest text size, with the launcher and the Chat / Task switch")
            capture("largest-text-home", appearance)
            openPicker(app, on: "On Device")
            capture("largest-text-picker", appearance)
        }
    }

    /// The start screen with a long local model name picked: the full name, centred, with its chevron (operator: a phone
    /// showed "I… >" left of centre).
    func testEmptyChatLongModelName() {
        forEachAppearance(extra: ["-ARDemoTooBigInstalled", "YES"]) { app, appearance in
            openPicker(app, on: "On Device")
            let row = app.buttons["model-row.gguf/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            let title = app.buttons["Model"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertTrue((title.value as? String ?? "").contains("Llama 3.1"), "the long model is picked: \(String(describing: title.value))")
            XCTAssertTrue(app.descendants(matching: .any)["home.greeting"].waitForExistence(timeout: 5), "still the start screen")
            capture("empty-chat-long-model", appearance)
        }
    }

    /// Apple Intelligence on Private Cloud Compute, ready: a row of the Cloud scope with its 32K context.
    func testModelPickerPCC() {
        forEachAppearance(extra: ["-ARDemoPCC", "available"]) { app, appearance in
            openPicker(app, on: "Cloud")
            XCTAssertTrue(app.buttons["model-row.apple/pcc"].waitForExistence(timeout: 5))
            capture("model-picker-pcc", appearance)
        }
    }

    /// A build without the entitlement: Private Cloud Compute is under Not available with its reason.
    func testModelPickerPCCNotEntitled() {
        forEachAppearance(extra: ["-ARDemoPCC", "notEntitled"]) { app, appearance in
            openPicker(app, on: "Cloud")
            let row = app.buttons["model-picker.not-available"]
            scrollTo(row, in: app)
            row.tap()
            let reason = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "not yet allowed")).firstMatch
            scrollTo(reason, in: app)
            capture("model-picker-pcc-not-entitled", appearance)
        }
    }

    /// An installed model the estimate doubts: listed with the downloaded ones, with its quiet line.
    func testModelPickerTooBigInstalled() {
        forEachAppearance(extra: ["-ARDemoTooBigInstalled", "YES"]) { app, appearance in
            openPicker(app, on: "On Device")
            let row = app.buttons["model-row.gguf/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            capture("model-picker-too-big-installed", appearance)
        }
    }

    /// Browse all models searched for a model the estimate calls too big: listed, with its quiet line.
    func testBrowseTooBig() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            let manage = button(app, containing: "On-Device Models")
            scrollTo(manage, in: app)
            manage.tap()
            XCTAssertTrue(app.navigationBars["On-Device Models"].waitForExistence(timeout: 10))
            let browse = app.buttons["local.browse"]
            scrollTo(browse, in: app)
            browse.tap()
            let search = app.searchFields["Search models"]
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText("Qwen3 14B")
            XCTAssertTrue(button(app, containing: "Qwen3 14B").waitForExistence(timeout: 5))
            capture("browse-too-big", appearance)
        }
    }

    /// The list, the page of the bot that waits, the page of a saved one with runs, its schedules, the two steps that make
    /// a bot, and the choice of a face.
    func testAgents() {
        forEachAppearance { app, appearance in
            app.showAgents()
            capture("agents-list", appearance)
            app.showAgent("demo-agent-trip", "Trip planner")
            capture("agents-waiting", appearance)
            app.goBack(from: "Trip planner", to: "Bots")
            app.showAgent("demo-agent-news", "Morning news")
            capture("agents-page", appearance)
            app.element("agent.schedules").tap()
            XCTAssertTrue(app.navigationBars["When It Runs"].waitForExistence(timeout: 10))
            capture("agents-schedules", appearance)
            app.goBack(from: "When It Runs", to: "Morning news")
            app.goBack(from: "Morning news", to: "Bots")
            app.newInBots("New Bot")
            let example = app.element("new-bot.example.Morning news")
            XCTAssertTrue(example.waitForExistence(timeout: 10))
            example.tap()
            capture("agents-new", appearance)
            app.element("new-bot.next").tap()
            XCTAssertTrue(app.element("agent-form.icon").waitForExistence(timeout: 10))
            capture("agents-new-check", appearance)
            app.element("agent-form.icon").tap()
            XCTAssertTrue(app.element("face.surprise").waitForExistence(timeout: 10))
            capture("agents-face", appearance)
        }
    }

    func testHub() {
        forEachAppearance { app, appearance in
            if UIDevice.current.userInterfaceIdiom == .phone {
                showSidebar(app)
                tapRow(app.settingsEntry)
                tapRow(button(app, containing: "On-Device Models"))
            } else {
                // From the picker: the account in the sidebar shows the credit, and an App Store picture shows no prices.
                XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
                app.buttons["Model"].tap()
                XCTAssertTrue(app.tabsControl.waitForExistence(timeout: 5))
                app.tabsControl.buttons["On Device"].tap()
                tapRow(app.buttons["Browse models"])
            }
            XCTAssertTrue(app.navigationBars["On-Device Models"].waitForExistence(timeout: 10))
            capture("hub", appearance)
        }
    }

    /// Browse all models scrolled to the experimental Inkling 2 Mini row (its symbol tile, size and fit line).
    func testHubInkling() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            let manage = button(app, containing: "On-Device Models")
            scrollTo(manage, in: app)
            manage.tap()
            XCTAssertTrue(app.navigationBars["On-Device Models"].waitForExistence(timeout: 10))
            let browse = app.buttons["local.browse"]
            scrollTo(browse, in: app)
            browse.tap()
            let inkling = button(app, containing: "Inkling 2 Mini")
            scrollTo(inkling, in: app)
            capture("hub-inkling", appearance)
        }
    }

    /// On-Device Models with a model the catalog dropped (Qwen3 0.6B), scrolled to its Installed row, then Storage.
    func testModelStorage() {
        forEachAppearance(extra: ["-ARDemoOffCatalog", "YES"]) { app, appearance in
            open(app, footer: "Settings")
            let manage = button(app, containing: "On-Device Models")
            scrollTo(manage, in: app)
            manage.tap()
            XCTAssertTrue(app.navigationBars["On-Device Models"].waitForExistence(timeout: 10))
            let dropped = button(app, containing: "Qwen3-0.6B")
            scrollTo(dropped, in: app)
            capture("local-off-catalog", appearance)
            app.swipeDown(); app.swipeDown()
            let storage = app.descendants(matching: .any).matching(identifier: "local.storage").firstMatch
            scrollTo(storage, in: app)
            storage.tap()
            XCTAssertTrue(app.navigationBars["Storage"].waitForExistence(timeout: 10))
            capture("storage", appearance)
        }
    }

    private func openApps(_ app: XCUIApplication) {
        app.revealSidebar(whenVisible: app.appsEntry)
        tapRow(app.appsEntry)
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["apps-tile-email-triage"].waitForExistence(timeout: 5))
    }

    /// The model row's logo once filled the whole Decisions sheet: a picker dropped the logo's frame (ab9181a).
    private func assertNoGiantImages(_ app: XCUIApplication, _ screen: String, maxHeight: CGFloat = 60) {
        // The system's dimming view behind a sheet reports itself as an image taller than the limit.
        for image in app.images.allElementsBoundByIndex
        where image.exists && image.identifier != "AdditionalDimmingOverlay" {
            XCTAssertLessThan(image.frame.height, maxHeight,
                              "an image in \(screen) is \(image.frame.height) pt tall: id '\(image.identifier)', label '\(image.label)', frame \(image.frame)")
        }
    }

    func testDecisions() {
        forEachAppearance { app, appearance in
            openApps(app)
            assertNoGiantImages(app, "Apps")
            capture("apps", appearance)
        }
    }

    /// A text app: a sample, Run, the answer as one sentence and its bars.
    func testDecisionTextApp() {
        forEachAppearance { app, appearance in
            openApps(app)
            app.buttons["apps-tile-email-triage"].tap()
            let sample = app.buttons["decisions-sample-Needs a reply"]
            XCTAssertTrue(sample.waitForExistence(timeout: 10))
            sample.tap()
            app.buttons["decisions-run"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["decisions-result-line"].waitForExistence(timeout: 10))
            assertNoGiantImages(app, "a decision app")
            app.swipeUp()
            capture("decision-text-result", appearance)
        }
    }

    /// A photo app: the demo receipt (the Simulator has no camera), Run, the answer.
    func testDecisionPhotoApp() {
        forEachAppearance(extra: ["-ARDemoDecisionPhoto", "YES"]) { app, appearance in
            openApps(app)
            app.buttons["apps-tile-receipt-sort"].tap()
            XCTAssertTrue(app.buttons["Remove photo"].waitForExistence(timeout: 15), "the demo photo is in the row")
            capture("decision-photo-ready", appearance)
            app.buttons["decisions-run"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["decisions-result-line"].waitForExistence(timeout: 10))
            // The 88 pt photo tile fills its square, so XCUITest reports the photo's unclipped height (117 pt for the
            // 3:4 demo receipt). A giant image is the height of the sheet.
            assertNoGiantImages(app, "a decision app", maxHeight: 200)
            app.swipeUp()
            capture("decision-photo-result", appearance)
        }
    }

    /// Traffic sign: photo first, the demo stop sign (the Simulator has no camera), Run, the answer.
    func testDecisionTrafficSign() {
        forEachAppearance(extra: ["-ARDemoDecisionPhoto", "YES"]) { app, appearance in
            openApps(app)
            app.buttons["apps-tile-traffic-sign"].tap()
            XCTAssertTrue(app.buttons["Remove photo"].waitForExistence(timeout: 15), "the demo sign is in the row")
            capture("decision-sign-ready", appearance)
            app.buttons["decisions-run"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["decisions-result-line"].waitForExistence(timeout: 10))
            assertNoGiantImages(app, "a decision app", maxHeight: 200)
            app.swipeUp()
            capture("decision-sign-result", appearance)
        }
    }

    /// The custom decision, empty and then filled by a sample.
    func testDecisionCustom() {
        forEachAppearance { app, appearance in
            openApps(app)
            app.buttons["apps-tile-custom"].tap()
            XCTAssertTrue(app.navigationBars["Custom decision"].waitForExistence(timeout: 10))
            capture("decision-custom-empty", appearance)
            let sample = app.buttons["decisions-sample-Email"]
            XCTAssertTrue(sample.waitForExistence(timeout: 5))
            sample.tap()
            capture("decision-custom-filled", appearance)
        }
    }

    /// Extract from the + menu: empty, with a document, with fields, and with one field's source marked.
    private func extractShot(_ stage: String?, _ name: String, tapsField: String? = nil) {
        forEachAppearance(extra: stage.map { ["-ARDemoExtract", $0] } ?? []) { app, appearance in
            XCTAssertTrue(app.element(UITestIDs.homeGreeting).waitForExistence(timeout: 15), "the empty chat is up")
            XCTAssertTrue(app.openPlusMore(), "+ has More")
            // More lists Read text (opens Paper) above Extract fields: take the item by its own id.
            let item = app.menuRow("composer.extract")
            XCTAssertTrue(item.waitForExistence(timeout: 5), "Extract fields is in + › More")
            waitUntilHittable(item)
            item.tap()
            XCTAssertTrue(app.navigationBars["Extract"].waitForExistence(timeout: 10),
                          "the Extract sheet opened (Read text would open Paper instead)")
            XCTAssertTrue(app.buttons["extract-source"].waitForExistence(timeout: 5), "the Extract form shows its document source row")
            if stage == "fields" || stage == "selected" {
                XCTAssertTrue(app.buttons["extract-field-Total"].waitForExistence(timeout: 5), "the demo fields list Total")
            }
            if let tapsField { app.buttons["extract-field-\(tapsField)"].tap() }
            if stage == "fields" {
                // iPhone: the last fields start below the Extract button, and the picture is of all of them.
                let last = app.buttons["extract-field-Payment method"]
                let bar = app.buttons["extract-run"]
                var swipes = 0
                while !(last.exists && last.frame.maxY <= bar.frame.minY) && swipes < 4 {
                    app.swipeUp()
                    swipes += 1
                }
                XCTAssertTrue(last.exists && last.frame.maxY <= bar.frame.minY, "every field is above the Extract button")
            }
            capture(name, appearance)
        }
    }

    func testExtractEmpty() { extractShot(nil, "extract-empty") }
    func testExtractWithADocument() { extractShot("document", "extract-document") }
    func testExtractWithFields() { extractShot("fields", "extract-fields") }
    func testExtractWithOneFieldHighlighted() { extractShot("selected", "extract-highlighted") }

    func testAttachmentChip() {
        forEachAppearance(extra: ["-ARDemoAttachFile", "YES"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["attachment-chip.notes.txt"].waitForExistence(timeout: 20))
            capture("attachment-chip", appearance)
        }
    }

    func testSettings() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            capture("settings", appearance)
        }
    }

    /// The pages of Settings > Chat, and About.
    func testSettingsPages() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            for (row, shot) in [("About", "settings-about"), ("Chat Behavior", "settings-chat-behavior"), ("Shortcuts & Controls", "settings-shortcuts")] {
                let parent = row == "About" ? "Settings" : "Chat"
                if row == "Chat Behavior" {
                    app.openChatSettings()
                    capture("settings-chat", appearance)
                }
                let element = button(app, containing: row)
                scrollTo(element, in: app)
                element.tap()
                XCTAssertTrue(app.navigationBars[row].waitForExistence(timeout: 5), "\(row) page")
                capture(shot, appearance)
                app.goBack(from: row, to: parent)
            }
        }
    }

    /// Settings > Memory with a few items, in the order the page groups them.
    func testSettingsMemory() {
        forEachAppearance(extra: ["-ARDemoMemories", "YES"]) { app, appearance in
            open(app, footer: "Settings")
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            app.openChatSettings()
            let element = button(app, containing: "Memory")
            scrollTo(element, in: app)
            element.tap()
            XCTAssertTrue(app.navigationBars["Memory"].waitForExistence(timeout: 5))
            capture("settings-memory", appearance)
            app.swipeUp()
            capture("settings-memory-more", appearance)
        }
    }

    func testSettingsAccount() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            let row = app.buttons["account.row"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 5))
            capture("settings-account-page", appearance)
        }
    }

    func testSettingsAccountSignedOut() {
        forEachAppearance(extra: ["-ARDemoSignedOut", "YES"]) { app, appearance in
            open(app, footer: "Settings")
            XCTAssertTrue(app.buttons["Sign in with AnyRouter"].waitForExistence(timeout: 10))
            capture("settings-account", appearance)
        }
    }

    func testLicenses() {
        forEachAppearance { app, appearance in
            open(app, footer: "Settings")
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            let about = button(app, containing: "About")
            scrollTo(about, in: app)
            about.tap()
            let licenses = app.buttons["Licenses"]
            XCTAssertTrue(licenses.waitForExistence(timeout: 5))
            licenses.tap()
            XCTAssertTrue(app.staticTexts["Licenses"].waitForExistence(timeout: 5))
            capture("licenses", appearance)
        }
    }
}

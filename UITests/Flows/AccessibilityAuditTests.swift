import XCTest

/// One rule: "Contrast nearly passed" is a note in the attachment, not a failure. It fires on the system's own
/// secondaryLabel text (section headers, row subtitles), which the HIG prescribes for that role; making that text
/// primary to pass would break the hierarchy. A second note: "Dynamic Type font sizes are partially unsupported". It
/// fired on the home greeting and subtitle (.largeTitle, .subheadline) and on stock section headers (verify-ui
/// 46175057758), yet at AccessibilityXXXL they grow in full (screenshots 46191650965, testLargestTextSize): an audit
/// false positive. "Contrast failed", clipped text, hit areas and fully unsupported Dynamic Type still fail, except the
/// false alarms in `falseAlarms`, each one element on one screen with the reason.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    private let auditTypes: XCUIAccessibilityAuditType = [.hitRegion, .contrast, .textClipped, .dynamicType]
    private let appearances = ["light", "dark"]

    /// One finding that was checked by hand and is not a fault. It covers one finding, so a second one of the same kind on
    /// the screen still fails. Never add one for a whole kind or a whole screen.
    private struct FalseAlarm {
        let screens: [String]
        /// nil is both.
        var appearance: String?
        let kind: String
        /// A part of the finding's line, or empty for a finding the audit gives no element for.
        let element: String
        let reason: String

        func covers(_ line: String, _ screen: String, _ appearance: String) -> Bool {
            guard screens.contains(screen), line.contains("| \(kind) |") else { return false }
            guard self.appearance == nil || self.appearance == appearance else { return false }
            return element.isEmpty ? line.hasSuffix("| id= label=") : line.contains(element)
        }
    }

    /// The three tabs of the model picker share its title and search field.
    private static let modelPickerTabs = ["model-picker-on-device", "model-picker-local", "model-picker-anyrouter"]

    /// Checked on the pictures and recordings of a full run (iPhone 17 Pro, light and dark). "Pushed": the audit sets every
    /// text size up to the largest. The text grows in full and wraps, and only its row moves below the edge of the list,
    /// where a person scrolls to it.
    private static let falseAlarms: [FalseAlarm] = [
        FalseAlarm(screens: ["agent-page"], kind: "Text clipped", element: "label=Run Now type=", reason: "pushed"),
        FalseAlarm(screens: ["agent-page"], kind: "Text clipped", element: "label=Runs type=", reason: "pushed"),
        FalseAlarm(screens: ["agent-page"], kind: "Text clipped", element: "", reason: "pushed: a row below Runs"),
        FalseAlarm(screens: ["chat-list"], kind: "Text clipped", element: "", reason: "pushed: the last chat above the tab bar"),
        FalseAlarm(
            screens: ["chat-list"], kind: "Text clipped", element: "label=Search chats type=45",
            reason: "the system search field: both words are whole at the largest size"),
        FalseAlarm(screens: ["model-picker-local"], kind: "Text clipped", element: "label=Browse models type=", reason: "pushed"),
        FalseAlarm(
            screens: modelPickerTabs, kind: "Text clipped", element: "label=Search models type=45",
            reason: "the system search field: both words are whole at the largest size"),
        FalseAlarm(
            screens: modelPickerTabs, appearance: "dark", kind: "Contrast failed",
            element: "label=Search models type=45",
            reason: "the system search field's own placeholder: 3.2:1 on iOS 27. The system sets that colour, not the app"),
        FalseAlarm(
            screens: modelPickerTabs, appearance: "dark", kind: "Contrast failed",
            element: "label=Model type=48", reason: "the system sheet title: white on dark, 17:1"),
        FalseAlarm(
            screens: ["new-bot"], appearance: "dark", kind: "Contrast failed", element: "label=New Bot type=48",
            reason: "the system sheet title: white on dark, 17:1"),
        FalseAlarm(
            screens: ["new-bot"], kind: "Contrast failed", element: "id=new-bot.next label=Next type=9 (disabled)",
            reason: "off until a sentence is typed; an inactive control has no contrast minimum (WCAG 1.4.3)"),
        FalseAlarm(
            screens: ["new-bot"], kind: "Contrast failed", element: "id=new-bot.cancel label=Cancel type=9",
            reason: "the system button in the sheet's bar: 18.6:1 light, 10.7:1 dark"),
        FalseAlarm(
            screens: ["chat"], kind: "Text clipped", element: "label=actor Counter {",
            reason: "code keeps its lines and scrolls sideways in its block"),
        FalseAlarm(
            screens: ["channel-plan"], kind: "Contrast failed", element: "label=Morning news helped type=48 (behind the navigation bar)",
            reason: "scrolled out of sight behind the bar, so the audit measures the bar"),
        // Pixels of run 51243019792. A frame in `element` is a place the reason depends on: the same text somewhere else fails.
        FalseAlarm(
            screens: ["home", "home-clipboard"], appearance: "light", kind: "Contrast failed", element: "label=AnyRouter type=48",
            reason: "the model name in the bar: black on white, 19.9:1. Its frame is the whole button"),
        FalseAlarm(
            screens: ["home", "home-clipboard"], appearance: "light", kind: "Contrast failed", element: "label=More presets type=48",
            reason: "black on white, 20.6:1. Its frame is the whole row"),
        FalseAlarm(
            screens: ["chat"], kind: "Contrast failed",
            element: "label=Explain Swift actors in a few lines, with a small example. type=48 frame=(78.0, -37.",
            reason: "scrolled above the screen; in view the bubble is 15:1 or more"),
        FalseAlarm(
            screens: ["hub"], kind: "Contrast failed", element: "label=Qwen 3.5 0.8B type=48 frame=(72.0, 745.",
            reason: "just above the tab bar, in the system's fade: 20.1:1 light, 16.8:1 dark"),
        FalseAlarm(
            screens: ["hub"], kind: "Contrast failed", element: "label=GGUF · 532.5 MB type=48 frame=(72.0, 767.",
            reason: "secondary text, a note elsewhere, in the fade above the tab bar: 3.3:1 light, 4.6:1 dark"),
        FalseAlarm(
            screens: ["hub"], kind: "Contrast failed", element: "label=Voice type=48 frame=(34.33333206176758, 850.",
            reason: "under the tab bar, where the system fades the list out; a person scrolls to it"),
        // Pictures of run 51800262980: these rows are partly covered by the tab bar, or lie below it.
        FalseAlarm(
            screens: ["hub"], kind: "Contrast failed", element: "label=Browse all models type=48 frame=(34.33333206176758, 779.",
            reason: "under the tab bar, where the system fades the list out; a person scrolls to it"),
        FalseAlarm(
            screens: ["settings"], kind: "Contrast failed", element: "label=Privacy type=48 frame=(33.66666793823242, 782.",
            reason: "under the tab bar, where the system fades the list out; a person scrolls to it"),
        FalseAlarm(
            screens: ["settings"], kind: "Contrast failed", element: "label=Diagnostics type=48 frame=(33.66666793823242, 834.",
            reason: "under the tab bar, where the system fades the list out; a person scrolls to it"),
        FalseAlarm(
            screens: ["settings"], kind: "Contrast failed", element: "label=Integrations type=48 frame=(29.66666603088379, 734.",
            reason: "just above the tab bar, in the system's fade: 20.5:1 light, 16.9:1 dark"),
        FalseAlarm(
            screens: ["settings"], kind: "Contrast failed", element: "label=App type=48 frame=(16.0, 844.",
            reason: "under the tab bar, where the system fades the list out; a person scrolls to it")
    ]

    /// What the audit says in full about findings it gives no element for. Only for the attachment, never compared.
    private var unnamedDetails: Set<String> = []

    private func issues(_ app: XCUIApplication) -> [String]? {
        var found: [String] = []
        let navigationBar = app.navigationBars.firstMatch
        let barFrame = navigationBar.exists ? navigationBar.frame : .zero
        do {
            try app.performAccessibilityAudit(for: auditTypes) { issue in
                let id = issue.element?.identifier ?? ""
                let label = (issue.element?.label ?? "").replacingOccurrences(of: "\n", with: " ")
                var place = ""
                if let element = issue.element {
                    let frame = element.frame
                    let isBehindBar = barFrame.contains(CGPoint(x: frame.midX, y: frame.midY))
                    place = " type=\(element.elementType.rawValue)"
                    if !element.isEnabled { place += " (disabled)" }
                    if isBehindBar { place += " (behind the navigation bar)" }
                    place += " frame=\(frame)"
                } else {
                    self.unnamedDetails.insert("\(issue.compactDescription): \(issue.detailedDescription)")
                }
                found.append("\(issue.auditType.rawValue) | \(issue.compactDescription) | id=\(id) label=\(label)\(place)")
                return true
            }
        } catch {
            return nil
        }
        return found
    }

    /// Audits twice, a second apart, after the screen has settled. Only an issue seen in both passes is reported:
    /// one that shows in a single pass came from a screen still animating (sheet, tab switch).
    private func audit(_ app: XCUIApplication, _ screen: String, _ appearance: String) {
        unnamedDetails = []
        sleep(1)
        guard let first = issues(app) else {
            XCTFail("\(screen) (\(appearance)): the audit itself failed")
            return
        }
        sleep(1)
        guard let second = issues(app) else {
            XCTFail("\(screen) (\(appearance)): the audit itself failed")
            return
        }
        let stable = first.filter(second.contains)
        let isNote = { (line: String) in
            line.contains("| Contrast nearly passed |") || line.contains("| Dynamic Type font sizes are partially unsupported |")
        }
        let nearlyPassed = stable.filter(isNote)
        var alarms = Self.falseAlarms.filter { $0.screens.contains(screen) }
        var excepted: [String] = []
        var failing: [String] = []
        for line in stable where !isNote(line) {
            if let index = alarms.firstIndex(where: { $0.covers(line, screen, appearance) }) {
                excepted.append("false alarm (\(alarms.remove(at: index).reason)): \(line)")
            } else {
                failing.append(line)
            }
        }
        let transient = Set(first).symmetricDifference(Set(second)).count
        let note = "\(failing.count) stable issue(s), \(transient) seen in only one pass (animation)"
            + ", \(nearlyPassed.count) noted, not failed (contrast nearly passed, Dynamic Type partially unsupported)"
            + ", \(excepted.count) known false alarm(s)"
        let details = unnamedDetails.sorted().map { "unnamed, in full: \($0)" }
        let attachment = XCTAttachment(string: ([note] + failing + excepted + nearlyPassed + details).joined(separator: "\n"))
        attachment.name = "audit-\(screen)-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard !failing.isEmpty else { return }
        keepEvidence("\(screen)-\(appearance)", ([note] + failing + details).joined(separator: "\n"))
        XCTFail("\(screen) (\(appearance)): \(note)\n\((failing + details).joined(separator: "\n"))")
    }

    /// The picture a false-alarm entry needs, next to the findings, outside the result bundle.
    private func keepEvidence(_ name: String, _ findings: String) {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !path.isEmpty else { return }
        let dir = URL(fileURLWithPath: path).appendingPathComponent("accessibility")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        try? findings.write(to: dir.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    }

    private func button(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func eachAppearance(_ extra: [String] = [], _ body: (XCUIApplication, String) -> Void) {
        for appearance in appearances {
            let app = XCUIApplication.launchedOnDemoData(appearance: appearance, extra: extra)
            body(app, appearance)
            app.terminate()
        }
    }

    func testHome() {
        eachAppearance { app, appearance in
            XCTAssertTrue(app.element(UITestIDs.homeSubtitle).waitForExistence(timeout: 15))
            XCTAssertTrue(app.descendants(matching: .any)["composer.suggestions"].waitForExistence(timeout: 10))
            audit(app, "home", appearance)
        }
        UIPasteboard.general.string = "Can you send me the revised budget by Friday?"
        eachAppearance(["-ARDemoClipboard", "YES"]) { app, appearance in
            XCTAssertTrue(app.descendants(matching: .any)["composer.suggestion.preset.fix-english"].waitForExistence(timeout: 15))
            audit(app, "home-clipboard", appearance)
        }
    }

    func testChatWithAMessage() {
        eachAppearance { app, appearance in
            app.revealSidebar(whenVisible: app.staticTexts["Explain Swift actors"])
            app.staticTexts["Explain Swift actors"].tap()
            XCTAssertTrue(app.replyText("Key points:").waitForExistence(timeout: 10))
            audit(app, "chat", appearance)
        }
    }

    func testChatList() {
        eachAppearance { app, appearance in
            app.revealSidebar(whenVisible: app.buttons["sidebar.compose"])
            audit(app, "chat-list", appearance)
        }
    }

    func testSettingsAndTheme() {
        eachAppearance { app, appearance in
            app.revealSidebar(whenVisible: button(app, containing: "Settings"))
            button(app, containing: "Settings").tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            audit(app, "settings", appearance)
            let theme = app.buttons["settings.theme"]
            var swipes = 0
            while !theme.isHittable && swipes < 8 { app.swipeUp(); swipes += 1 }
            XCTAssertTrue(theme.isHittable, "Appearance is reachable in Settings")
            theme.tap()
            XCTAssertTrue(app.buttons["Dark"].waitForExistence(timeout: 5))
            audit(app, "settings-theme", appearance)
        }
    }

    func testModelPicker() {
        eachAppearance { app, appearance in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            app.buttons["Model"].tap()
            let tabs = app.tabsControl
            XCTAssertTrue(tabs.waitForExistence(timeout: 5))
            tabs.buttons["On-device"].tap()
            XCTAssertTrue(app.buttons["model-row.apple/foundation"].waitForExistence(timeout: 5))
            audit(app, "model-picker-on-device", appearance)
            tabs.buttons["Local"].tap()
            XCTAssertTrue(app.buttons["model-picker.browse"].waitForExistence(timeout: 5))
            audit(app, "model-picker-local", appearance)
            tabs.buttons["Cloud"].tap()
            XCTAssertTrue(app.buttons["model-row.anyrouter/anthropic/claude-sonnet-4-6"].waitForExistence(timeout: 5))
            audit(app, "model-picker-anyrouter", appearance)
        }
    }

    func testAgents() {
        eachAppearance { app, appearance in
            app.showAgents()
            audit(app, "agents", appearance)
            app.showAgent("demo-agent-news", "Morning news")
            audit(app, "agent-page", appearance)
            app.goBack(from: "Morning news", to: "Bots")
            app.newInBots("New Bot")
            XCTAssertTrue(app.element("new-bot.sentence").waitForExistence(timeout: 10))
            audit(app, "new-bot", appearance)
        }
    }

    func testChannel() {
        eachAppearance { app, appearance in
            app.showAgents()
            app.openDemoChannel()
            XCTAssertTrue(app.element("channel.plan.continue").waitForExistence(timeout: 10), "the plan is on screen")
            audit(app, "channel-plan", appearance)
            app.element("channel.step").tap()
            XCTAssertTrue(app.element("channel-work.asked").waitForExistence(timeout: 10))
            audit(app, "channel-work", appearance)
        }
    }

    func testHub() {
        eachAppearance { app, appearance in
            app.revealSidebar(whenVisible: button(app, containing: "Settings"))
            button(app, containing: "Settings").tap()
            let manage = button(app, containing: "Local Models")
            var swipes = 0
            while !manage.isHittable && swipes < 8 {
                app.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(manage.isHittable, "Local Models is reachable in Settings")
            manage.tap()
            XCTAssertTrue(app.navigationBars["Local Models"].waitForExistence(timeout: 10))
            audit(app, "hub", appearance)
        }
    }
}

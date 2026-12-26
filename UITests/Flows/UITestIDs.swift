import XCTest

/// Accessibility identifiers the flow tests rely on, in one place. Add a constant here instead of typing a string in a test.
/// Never query by visible text for anything that is localized.
enum UITestIDs {
    static let composerInput = "composer.input"
    static let composerAction = "composer.action"
    static let homeSubtitle = "home.subtitle"
    static let mentionPanel = "mention.panel"
    static let mentionPrefix = "mention."
    static let mentionChipPrefix = "mention.chip."
    static let hubStorage = "hub.storage"
    static let chatMore = "chat.more"
    static let chatMode = "chat.mode"
    static let chatContext = "chat.context"
    static let homeGreeting = "home.greeting"
    static let suggestionPresetPrefix = "composer.suggestion.preset."
    static let suggestionMore = "composer.suggestion.more"
    static let suggestionEdit = "composer.suggestion.edit"

    /// The titles of menu rows. iOS 27 does not pass a menu row's identifier on, so `menuRow` finds it by its title there.
    static let menuTitles = [
        "composer.add-photos": "Photos", "composer.add-camera": "Camera", "composer.add-files": "Files",
        "composer.tools": "Tools", "composer.more": "More", "composer.presets": "Presets", "composer.plugins": "Plugins",
        "composer.read-text": "Read text", "composer.extract": "Extract fields", "composer.decide": "Decide about this",
        "composer.tool-group.device": "On device", "composer.tool-source.device": "Use tools on this device",
        suggestionEdit: "Edit Presets…", chatContext: "Context",
        chatMode: "Mode", "\(chatMode).chat": "Chat", "\(chatMode).task": "Task",
    ]
}


extension XCUIApplication {
    /// Any element with this identifier, whatever its type.
    func element(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// A row of an open menu, by its identifier or, on iOS 27, its title. A second line follows the title after a comma.
    func menuRow(_ id: String) -> XCUIElement {
        guard let title = UITestIDs.menuTitles[id] else { return element(id) }
        return descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (identifier == '' AND elementType == %d AND (label == %@ OR label BEGINSWITH %@))",
            id, Int(XCUIElement.ElementType.button.rawValue), title, title + ",")).firstMatch
    }

    /// Launches on demo data, with extra launch arguments.
    static func launchedOnDemoData(appearance: String? = nil, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-ARDemoData", "YES"]
        if let appearance { arguments += ["-ARAppearance", appearance] }
        app.launchArguments = arguments + extra
        app.launch()
        return app
    }

    /// The ids of the starter rows on screen, in order. More is not a starter (its id does not start with the preset prefix).
    func starterIDs() -> [String] {
        let rows = descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", UITestIDs.suggestionPresetPrefix))
            .allElementsBoundByIndex
        var seen: [String] = []
        for row in rows where !seen.contains(row.identifier) { seen.append(row.identifier) }
        return seen
    }

    /// Waits for the launcher to list any starter and returns their ids. The list follows the mode (Chat or Task), so no
    /// test names one preset id: which rows show depends on the mode and the model.
    func waitForStarterIDs(timeout: TimeInterval = 10, excluding old: [String] = []) -> [String] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let ids = starterIDs()
            if !ids.isEmpty, old.isEmpty || ids.contains(where: { !old.contains($0) }) { return ids }
            usleep(250_000)
        }
        return starterIDs()
    }

    /// Opens the Context sheet of the chat (… › Context).
    func openContext() -> Bool {
        let more = buttons[UITestIDs.chatMore]
        guard more.waitForExistence(timeout: 20) else { return false }
        more.tap()
        let context = menuRow(UITestIDs.chatContext)
        guard context.waitForExistence(timeout: 5) else { return false }
        context.tap()
        return element("context.heading").waitForExistence(timeout: 10)
    }

    /// Opens the composer's + menu.
    func openPlusMenu() -> Bool {
        guard buttons["Add"].waitForExistence(timeout: 15) else { return false }
        buttons["Add"].tap()
        return menuRow("composer.add-photos").waitForExistence(timeout: 5)
    }

    /// Closes an open menu with a tap beside it: left of the chat's menus at the top and above the + menu at the bottom.
    func dismissMenu() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.4)).tap()
        sleep(1)
    }

    /// Opens + › More, where Presets, Plugins, Read text, Extract fields and Decide about this are.
    func openPlusMore() -> Bool {
        guard openPlusMenu() else { return false }
        menuRow("composer.more").tap()
        return menuRow("composer.read-text").waitForExistence(timeout: 5)
    }

    /// Opens the Mode menu of the chat (… › Mode).
    func openModeMenu() -> Bool {
        let more = buttons[UITestIDs.chatMore]
        guard more.waitForExistence(timeout: 10) else { return false }
        more.tap()
        let mode = menuRow(UITestIDs.chatMode)
        guard mode.waitForExistence(timeout: 5) else { return false }
        mode.tap()
        return menuRow("\(UITestIDs.chatMode).chat").waitForExistence(timeout: 5)
    }

    /// Chooses "Chat" or "Task" in the Mode menu, which closes it.
    func selectMode(_ title: String) -> Bool {
        guard openModeMenu() else { return false }
        let item = menuRow("\(UITestIDs.chatMode).\(title.lowercased())")
        item.tap()
        return item.waitForNonExistence(timeout: 5)
    }

    func waitForKeyboard(present: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = present ? NSPredicate(format: "count > 0") : NSPredicate(format: "count == 0")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: keyboards)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}

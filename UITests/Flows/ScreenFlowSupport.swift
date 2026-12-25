import XCTest

@MainActor
enum FlowWait {
    static func until(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            usleep(200_000)
        }
        return condition()
    }
}

extension XCUIApplication {
    /// The first element of any type whose label contains `text`. A container with its own identifier can hide the
    /// labels of its children from a typed query, so this one does not care about the type.
    func labelled(containing text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    func words(of element: XCUIElement) -> String {
        element.label + " " + String(describing: element.value ?? "")
    }

    func showSettings() {
        let gear = settingsEntry
        revealSidebar(whenVisible: gear)
        gear.tap()
        XCTAssertTrue(navigationBars["Settings"].waitForExistence(timeout: 10), "Settings opened")
    }

    /// Drags the page under `bar` up until `element` can take a tap. A swipe at the app's centre lands beside a form
    /// sheet on iPad, and a lazy list has no row in the tree until it has scrolled to it. The drag starts above the keyboard:
    /// on the keyboard it moves nothing.
    func scrollPage(under bar: XCUIElement, until element: XCUIElement) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 12 {
            let keyboard = keyboards.firstMatch
            // The words above the keys are not part of the keyboard's frame, so this stays 100 points away.
            let down = keyboard.exists ? min(450, keyboard.frame.minY - 100 - bar.frame.midY) : 450
            let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: down))
            start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
            tries += 1
        }
    }

    /// A row of a list whose label starts with `title`. Rows with a second line carry it in their label.
    func listRow(_ title: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// The pages one level down, in Settings > Chat.
    private static let chatSettingsPages: Set = ["Responses", "Presets", "Memory", "Skills", "Chat Behavior", "Shortcuts & Controls"]

    /// From the Settings root to its Chat page.
    func openChatSettings() {
        let row = buttons["settings.chat"]
        scrollPage(under: navigationBars["Settings"], until: row)
        XCTAssertTrue(row.isHittable, "the Chat row is reachable in Settings")
        row.tap()
        XCTAssertTrue(navigationBars["Chat"].waitForExistence(timeout: 10), "the Chat page of Settings opened")
    }

    func showSettingsPage(_ title: String) {
        showSettings()
        let isInChat = Self.chatSettingsPages.contains(title)
        if isInChat { openChatSettings() }
        let row = listRow(title)
        scrollPage(under: navigationBars[isInChat ? "Chat" : "Settings"], until: row)
        XCTAssertTrue(row.isHittable, "the \(title) row is reachable in Settings")
        row.tap()
        XCTAssertTrue(navigationBars[title].waitForExistence(timeout: 10), "the \(title) page opened")
    }

    func goBack(from title: String, to parent: String) {
        navigationBars[title].buttons["BackButton"].tap()
        XCTAssertTrue(navigationBars[parent].waitForExistence(timeout: 5), "back on \(parent)")
    }

    /// Opens the menu of a row with a long press and picks `title` from it.
    func choose(_ title: String, fromMenuOf row: XCUIElement) {
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the row for \(title) is there")
        row.press(forDuration: 1.2)
        let action = buttons[title].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 5), "a long press on the row offers \(title)")
        action.tap()
    }

    /// Taps the button `title` of an alert or a confirmation. iOS lists such a button twice when it has an identifier, one
    /// inside the other. A second one somewhere else is a button that a person sees twice.
    func answer(_ title: String) {
        let matches = buttons.matching(identifier: title)
        let button = matches.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "\(title) is offered")
        let isOne = FlowWait.until {
            let place = button.frame.insetBy(dx: -1, dy: -1)
            return matches.allElementsBoundByIndex.allSatisfy { place.contains($0.frame) }
        }
        XCTAssertTrue(isOne, "there is one button \(title)")
        button.tap()
    }

    /// Closes a confirmation without an answer. In a popover iOS leaves out Cancel, and a tap beside it closes it.
    func closeWithoutAnswer(_ question: XCUIElement) {
        let popover = popovers.firstMatch
        if popover.exists {
            let window = windows.firstMatch
            let isHigh = popover.frame.midY < window.frame.midY
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: isHigh ? 0.9 : 0.1)).tap()
        } else {
            buttons["Cancel"].tap()
        }
        XCTAssertTrue(question.waitForNonExistence(timeout: 5), "the question closes without an answer")
    }

    /// Taps a switch at its trailing edge (a tap at the centre lands on the label) and reports whether its value changed.
    func flipSwitch(_ toggle: XCUIElement) -> Bool {
        let before = toggle.value as? String
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        return FlowWait.until(5) { (toggle.value as? String) != before }
    }
}

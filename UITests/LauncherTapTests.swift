import XCTest

/// Issue #83: a tap on a launcher row of an empty chat did nothing on a phone. Every visible row is tapped the way a finger
/// does (the middle of the row, then near each edge, with the keyboard down and up) and must leave the full prompt in the
/// field, the field focused, the keyboard up with the field above it, and nothing sent. Demo data, an empty clipboard.
/// The launcher follows the Chat / Task switch, so every check runs in both modes and takes the rows it finds.
@MainActor
final class LauncherTapTests: XCTestCase {
    private enum Spot {
        case middle
        case leadingEdge
        case trailingEdge

        /// Where in the row the tap lands (the row spans the page width, so the edges are near the margins).
        var offset: CGVector? {
            switch self {
            case .middle: nil
            case .leadingEdge: CGVector(dx: 0.03, dy: 0.5)
            case .trailingEdge: CGVector(dx: 0.97, dy: 0.5)
            }
        }
    }

    /// The segment of the Chat / Task switch a run starts in. Demo data launches in Task (the demo model takes tools).
    private enum Mode: String, CaseIterable { case task = "Task", chat = "Chat" }

    private func launch(_ mode: Mode) -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData()
        XCTAssertTrue(app.element(UITestIDs.homeGreeting).waitForExistence(timeout: 15), "the empty chat is up")
        let before = app.waitForStarterIDs()
        XCTAssertTrue(app.selectMode(mode.rawValue), "the \(mode.rawValue) segment of \(UITestIDs.composerMode) is selected")
        if !before.isEmpty, mode == .chat {
            // The rows change with the mode: wait until the old rows are gone before reading the new ones.
            _ = app.waitForStarterIDs(excluding: before)
        }
        return app
    }

    /// The ids of the starter rows on screen, in order (More is not a starter).
    private func starterIDs(_ app: XCUIApplication, _ mode: Mode) -> [String] {
        let ids = app.waitForStarterIDs()
        XCTAssertFalse(ids.isEmpty, "an empty clipboard offers the starters in \(mode.rawValue) mode")
        XCTAssertGreaterThanOrEqual(ids.count, 2, "the \(mode.rawValue) launcher lists starters; found \(ids)")
        return ids
    }

    /// What Settings > About > Diagnostics lists as main-thread stalls, read only when a check has failed (the app's own
    /// watchdog keeps them), so a failure says whether the app hung on the tap.
    private func stallReport(_ app: XCUIApplication) -> String {
        app.showSettingsPage("About")
        let link = app.listRow("Diagnostics")
        guard link.waitForExistence(timeout: 20) else { return "no Diagnostics row" }
        link.tap()
        let list = app.element("diagnostics.list")
        guard list.waitForExistence(timeout: 20) else { return "no Diagnostics list" }
        let labels = list.staticTexts.allElementsBoundByIndex.map(\.label)
        return "Diagnostics: " + (labels.drop { $0 != "Main-thread stalls" }.joined(separator: " | "))
    }

    private func fieldText(_ field: XCUIElement) -> String { field.value as? String ?? "" }

    /// Taps one row and checks what the person sees: the prompt in the field, the field focused, the keyboard up and the
    /// field above it. The blank the prompt selects is not readable from a UI test; the unit tests cover its range.
    private func tap(_ id: String, at spot: Spot, in app: XCUIApplication, keyboardUp: Bool) {
        let field = app.element(UITestIDs.composerInput)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the composer field is on screen")
        if keyboardUp {
            field.tap()
            XCTAssertTrue(app.waitForKeyboard(present: true), "the keyboard is up before the tap")
        }
        let before = fieldText(field)
        let row = app.element(id)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(id) is on screen")
        XCTAssertTrue(row.isHittable, "\(id) takes taps: nothing covers it (frame \(row.frame))")
        let tapped = Date()
        if let offset = spot.offset { row.coordinate(withNormalizedOffset: offset).tap() } else { row.tap() }
        func since() -> String { String(format: "%.1fs after the tap", Date().timeIntervalSince(tapped)) }

        let filled = NSPredicate(format: "value != %@ AND value != ''", before)
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: filled, object: field)], timeout: 15),
                       .completed, "\(id) at \(spot) put its prompt in the field (field says \"\(fieldText(field))\", \(since()); \(stallReport(app)))")
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        let filledAfter = since()
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 15), .completed,
                       "\(id) at \(spot) left the field focused (filled \(filledAfter), gave up \(since()); \(stallReport(app)))")
        XCTAssertTrue(app.waitForKeyboard(present: true), "\(id) at \(spot) left the keyboard up")
        XCTAssertTrue(field.isHittable, "the filled field is on screen")
        let keyboard = app.keyboards.firstMatch
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "the filled field is above the keyboard")
        // A send empties the field, so the prompt still being there is the proof nothing went out.
        XCTAssertFalse(fieldText(field).isEmpty, "a tap fills the field and never sends")
    }

    func testEveryRowFillsTheFieldAndFocusesIt() {
        for mode in Mode.allCases {
            var app = launch(mode)
            let ids = starterIDs(app, mode)
            for (index, id) in ids.enumerated() {
                if index > 0 {
                    app.terminate()
                    app = launch(mode)
                }
                tap(id, at: .middle, in: app, keyboardUp: false)
            }
            app.terminate()
        }
    }

    func testTheWholeRowTakesTheTap() {
        for mode in Mode.allCases {
            var app = launch(mode)
            let ids = starterIDs(app, mode)
            tap(ids[0], at: .leadingEdge, in: app, keyboardUp: false)
            app.terminate()
            app = launch(mode)
            tap(ids[1], at: .trailingEdge, in: app, keyboardUp: false)
            app.terminate()
        }
    }

    func testARowTapWithTheKeyboardAlreadyUp() {
        for mode in Mode.allCases {
            var app = launch(mode)
            let ids = starterIDs(app, mode)
            tap(ids[0], at: .middle, in: app, keyboardUp: true)
            app.terminate()
            app = launch(mode)
            tap(ids[ids.count - 1], at: .middle, in: app, keyboardUp: true)
            app.terminate()
        }
    }
}

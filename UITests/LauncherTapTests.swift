import XCTest

/// Issue #83: a tap on a launcher row of an empty chat did nothing on a phone. Every visible row is tapped the way a finger
/// does (the middle of the row, then near each edge, with the keyboard down and up) and must leave the full prompt in the
/// field, the field focused, the keyboard up with the field above it, and nothing sent. Demo data, an empty clipboard.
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

    private func launch() -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData()
        XCTAssertTrue(app.element(UITestIDs.homeGreeting).waitForExistence(timeout: 15), "the empty chat is up")
        return app
    }

    /// The ids of the starter rows on screen, in order (More is not a starter).
    private func starterIDs(_ app: XCUIApplication) -> [String] {
        XCTAssertTrue(app.element(UITestIDs.suggestionPresetPrefix + "write-professionally").waitForExistence(timeout: 10),
                      "an empty clipboard offers the starters")
        let rows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", UITestIDs.suggestionPresetPrefix))
            .allElementsBoundByIndex
        var seen: [String] = []
        for row in rows where !seen.contains(row.identifier) { seen.append(row.identifier) }
        return seen
    }

    private func fieldText(_ field: XCUIElement) -> String { field.value as? String ?? "" }

    /// Taps one row and checks what the person sees: the prompt in the field, the field focused, the keyboard up and the
    /// field above it. The blank the prompt selects is not readable from a UI test; the unit tests cover its range.
    private func tap(_ id: String, at spot: Spot, in app: XCUIApplication, keyboardUp: Bool) {
        let field = app.element(UITestIDs.composerInput)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if keyboardUp {
            field.tap()
            XCTAssertTrue(app.waitForKeyboard(present: true), "the keyboard is up before the tap")
        }
        let before = fieldText(field)
        let row = app.element(id)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(id) is on screen")
        XCTAssertTrue(row.isHittable, "\(id) takes taps: nothing covers it (frame \(row.frame))")
        if let offset = spot.offset { row.coordinate(withNormalizedOffset: offset).tap() } else { row.tap() }

        let filled = NSPredicate(format: "value != %@ AND value != ''", before)
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: filled, object: field)], timeout: 5),
                       .completed, "\(id) at \(spot) put its prompt in the field (field says \"\(fieldText(field))\")")
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "\(id) at \(spot) left the field focused")
        XCTAssertTrue(app.waitForKeyboard(present: true), "\(id) at \(spot) left the keyboard up")
        XCTAssertTrue(field.isHittable, "the filled field is on screen")
        let keyboard = app.keyboards.firstMatch
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "the filled field is above the keyboard")
        // A send empties the field, so the prompt still being there is the proof nothing went out.
        XCTAssertFalse(fieldText(field).isEmpty, "a tap fills the field and never sends")
    }

    func testEveryRowFillsTheFieldAndFocusesIt() {
        var app = launch()
        let ids = starterIDs(app)
        XCTAssertGreaterThanOrEqual(ids.count, 2, "the launcher lists starters; found \(ids)")
        for (index, id) in ids.enumerated() {
            if index > 0 {
                app.terminate()
                app = launch()
            }
            tap(id, at: .middle, in: app, keyboardUp: false)
        }
    }

    func testTheWholeRowTakesTheTap() {
        var app = launch()
        let ids = starterIDs(app)
        XCTAssertGreaterThanOrEqual(ids.count, 2, "the launcher lists starters; found \(ids)")
        tap(ids[0], at: .leadingEdge, in: app, keyboardUp: false)
        app.terminate()
        app = launch()
        tap(ids[1], at: .trailingEdge, in: app, keyboardUp: false)
    }

    func testARowTapWithTheKeyboardAlreadyUp() {
        var app = launch()
        let ids = starterIDs(app)
        XCTAssertGreaterThanOrEqual(ids.count, 2, "the launcher lists starters; found \(ids)")
        tap(ids[0], at: .middle, in: app, keyboardUp: true)
        app.terminate()
        app = launch()
        tap(ids[ids.count - 1], at: .middle, in: app, keyboardUp: true)
    }
}

import XCTest

/// A long chat opens with its newest messages. Older ones come in above when the reader reaches the top, and the text
/// the reader looks at stays where it is.
@MainActor
final class LongChatTests: XCTestCase {
    func testOlderMessagesComeInAboveTheTextOnScreen() {
        let app = XCUIApplication()
        // 60 messages: the newest 30 start with question 16.
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoLongThread", "60"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 20))
        let oldestAtFirst = question(16, in: app)
        let nextOlder = question(15, in: app)
        XCTAssertTrue(oldestAtFirst.waitForExistence(timeout: 5))
        XCTAssertFalse(nextOlder.exists, "older messages are not laid out when the chat opens")

        let window = app.windows.firstMatch
        let upper = window.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3))
        let lower = window.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.75))
        for _ in 0..<20 where !nextOlder.exists {
            upper.press(forDuration: 0.01, thenDragTo: lower, withVelocity: .fast, thenHoldForDuration: 0)
            sleep(1)
        }
        XCTAssertTrue(nextOlder.exists, "at the top the older messages come in")
        let frame = oldestAtFirst.frame
        XCTAssertGreaterThan(frame.minY, 0, "the text that was at the top is still there (\(frame))")
        XCTAssertLessThan(frame.minY, window.frame.height * 0.4, "the text that was at the top is still there (\(frame))")
    }

    /// A selectable text carries its words as the value or the label (ScrollJumpTests).
    private func question(_ number: Int, in app: XCUIApplication) -> XCUIElement {
        let words = "Question \(number):"
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch
    }
}

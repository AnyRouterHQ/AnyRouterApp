import XCTest

/// Composer: focus raises the keyboard, typing enables Send, sending shows the reply, a tap on the list dismisses the keyboard.
@MainActor
final class ComposerJourney: JourneyCase {
    func testTypeSendAndDismissKeyboard() {
        runPasses { app, _ in
            XCTAssertTrue(greeting(app).waitForExistence(timeout: 15))
            // Surprise me leads the row, so the Write professionally detail starts off the right edge.
            // Bring that card fully inside the window before the home shots.
            let write = app.buttons["composer.suggestion.preset.write-professionally"]
            XCTAssertTrue(write.waitForExistence(timeout: 5))
            bringCardOnScreen(write, in: app)
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(write.label.contains("a clear, polished message"), "saw \(write.label)")
            XCTAssertGreaterThanOrEqual(write.frame.minX, window.minX)
            XCTAssertLessThanOrEqual(write.frame.maxX, window.maxX, "card runs past the screen: \(write.frame) window \(window)")
            step("home")
            let subtitle = app.staticTexts["home.subtitle"]
            let before = subtitle.label
            greeting(app).tap()
            sleep(1)
            XCTAssertNotEqual(subtitle.label, before, "tapping the greeting swaps the subtitle for a tip")
            step("home-tip")
            audit(app, "home")

            let input = composer(app)
            input.tap()
            XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "tapping the field raises the keyboard")
            input.typeText("Hello there")
            let send = app.buttons["Send"]
            XCTAssertTrue(send.waitForExistence(timeout: 5))
            XCTAssertTrue(send.isEnabled, "text enables Send")
            // At large text the field can still be catching up when a KVC `value ==` check has already given up
            // (verify-ui 46580786404 timed out while the field held "Hello there").
            let typedAll = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (input.value as? String)?.contains("Hello there") == true
            }, object: input)
            if XCTWaiter().wait(for: [typedAll], timeout: 20) != .completed {
                XCTAssertEqual(input.value as? String, "Hello there", "the field holds the whole text, saw \(String(describing: input.value))")
            }
            step("typed")

            send.tap()
            XCTAssertTrue(app.staticTexts["Hello there"].waitForExistence(timeout: 10), "user message appears")
            XCTAssertTrue(app.replyText("This is a demo reply.").waitForExistence(timeout: 10), "demo reply appears")
            step("sent-and-replied")
            audit(app, "conversation")

            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            let hidden = NSPredicate(format: "count == 0")
            expectation(for: hidden, evaluatedWith: app.keyboards)
            waitForExpectations(timeout: 5)
            step("keyboard-dismissed")
        }
    }

    /// Drag the suggestion row until `card` sits fully inside the window. One drag by the overflow, not a fling.
    private func bringCardOnScreen(_ card: XCUIElement, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        let overflow = card.frame.maxX - window.maxX
        guard overflow > 1 else { return }
        let row = app.scrollViews["composer.suggestions"]
        let anchor = (row.exists ? row : card).coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        let end = anchor.withOffset(CGVector(dx: -(overflow + 24), dy: 0))
        anchor.press(forDuration: 0.05, thenDragTo: end)
        sleep(1)
    }
}

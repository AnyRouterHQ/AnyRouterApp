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
            XCTAssertGreaterThanOrEqual(write.frame.minX, window.minX - 8)
            XCTAssertLessThanOrEqual(write.frame.maxX, window.maxX + 8, "card runs past the screen: \(write.frame) window \(window)")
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

    /// Drag the suggestion row until `card` sits inside the window.
    /// A short press flings (left edge at -59). A slow drag on the scroll view did not move it
    /// (the light card stayed 2 pt past the edge). Drag from a point on the card, at a normal speed.
    private func bringCardOnScreen(_ card: XCUIElement, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        for _ in 0..<3 {
            let overflow = card.frame.maxX - (window.maxX - 12)
            let room = card.frame.minX - window.minX
            guard overflow > 8, room > 12 else { return }
            let shift = min(overflow, room - 12)
            let touchX = min(card.frame.maxX - 24, window.maxX - 24)
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(
                dx: (touchX - window.minX) / window.width,
                dy: (card.frame.midY - window.minY) / window.height))
            start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: -shift, dy: 0)))
            sleep(1)
        }
    }
}

import UIKit
import XCTest

/// A paste into the composer: what the device finds in it (JSON, here) leads the row as a chip that opens the details;
/// plain text gets no chip. Demo data; no model is called.
@MainActor
final class PasteChipTests: XCTestCase {
    /// Pastes from the field's edit menu, the way a person does. Reading the pasteboard may ask "Allow Paste" once.
    private func paste(_ text: String, into app: XCUIApplication) {
        UIPasteboard.general.string = text
        let input = app.descendants(matching: .any)["composer.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 15), "the composer is there")
        input.tap()
        input.press(forDuration: 1.2)
        let item = app.menuItems["Paste"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the field's edit menu offers Paste")
        item.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
    }

    func testAPastedJSONShowsAChipThatOpensItsDetails() {
        let app = XCUIApplication.launchedOnDemoData()
        paste(#"{"name": "Ada Lovelace", "role": "engineer", "tags": ["math", "code"]}"#, into: app)
        let chip = app.descendants(matching: .any)["composer.suggestion.detected"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "JSON gets a chip of its own")
        chip.tap()
        XCTAssertTrue(app.element("paste-card").waitForExistence(timeout: 5), "the chip opens the card")
        let sheet = app.navigationBars["Paste"]
        sheet.buttons["Close"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Close returns to the chat")
    }

    func testPlainTextShowsNoChip() {
        let app = XCUIApplication.launchedOnDemoData()
        paste("This sentence has a few mistakes in it, please fix them.", into: app)
        XCTAssertTrue(app.descendants(matching: .any)["composer.suggestions"].waitForExistence(timeout: 10), "the presets are offered")
        XCTAssertFalse(app.descendants(matching: .any)["composer.suggestion.detected"].exists, "plain text has no chip, a model reads it")
    }
}

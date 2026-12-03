import XCTest

/// The kind control shows only when a requirement allows several kinds. The chat allows one, so its picker has none.
@MainActor
final class ModelKindPickerTests: XCTestCase {
    func testTheChatPickerHasNoKindControl() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        let title = app.buttons["Model"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.tap()
        XCTAssertTrue(app.tabsControl.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["model-picker.kind"].exists, "one kind, no kind control")
    }
}

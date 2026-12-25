import XCTest

@MainActor
final class MemorySettingsTests: XCTestCase {
    private func button(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func openMemory() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        app.revealSidebar(whenVisible: button(app, "Settings"))
        button(app, "Settings").tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Settings opened")
        app.openChatSettings()
        // A row below the fold is not in the tree until the list scrolls to it (verify-ui 46091124302 waited for it in place).
        let row = button(app, "Memory")
        var tries = 0
        while (!row.exists || !row.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(row.isHittable, "the Memory row is reachable")
        row.tap()
        XCTAssertTrue(app.navigationBars["Memory"].waitForExistence(timeout: 10))
        return app
    }

    private func type(_ text: String, in app: XCUIApplication, replacing old: String = "") {
        // An alert drops the identifier of its field (verify-ui 51248487529).
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        if !old.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        field.typeText(text)
        app.alerts.buttons["Save"].tap()
    }

    func testAddEditAndDeleteAMemory() {
        let app = openMemory()
        XCTAssertTrue(app.staticTexts["No memories yet"].waitForExistence(timeout: 5), "an empty page says so")
        XCTAssertFalse(app.buttons["settings.memory.deleteAll"].isEnabled, "nothing to delete yet")

        app.buttons["settings.memory.add"].tap()
        app.buttons["Note"].tap()
        type("Buy oat milk", in: app)
        let added = button(app, "Buy oat milk")
        XCTAssertTrue(added.waitForExistence(timeout: 5), "the new item shows in its group")
        XCTAssertTrue(app.staticTexts["Pinned notes"].exists, "a note goes under Pinned notes")
        XCTAssertFalse(app.staticTexts["No memories yet"].exists)

        added.tap()
        type("Buy oat milk and tea", in: app, replacing: "Buy oat milk")
        XCTAssertTrue(button(app, "Buy oat milk and tea").waitForExistence(timeout: 5), "the edit is saved")

        app.choose("Delete", fromMenuOf: button(app, "Buy oat milk and tea"))
        XCTAssertTrue(app.staticTexts["No memories yet"].waitForExistence(timeout: 5), "deleting the last item brings the empty page back")
        app.buttons["undo"].tap()
        XCTAssertTrue(button(app, "Buy oat milk and tea").waitForExistence(timeout: 5), "Undo brings the memory back")

        button(app, "Buy oat milk and tea").tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 5), "the edit page can delete too")
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No memories yet"].waitForExistence(timeout: 5))
    }

    func testAnEmptyItemIsRefusedWithAReason() {
        let app = openMemory()
        app.buttons["settings.memory.add"].tap()
        app.buttons["Fact"].tap()
        XCTAssertTrue(app.alerts.buttons["Save"].waitForExistence(timeout: 5))
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Write something to remember."].waitForExistence(timeout: 5))
    }
}

import XCTest

/// The model title in the top bar opens the picker; picking a model changes the title. Uses demo data.
@MainActor
final class ModelPickerTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"]
        app.launch()
        return app
    }

    func testAnyRouterTabPickChangesTheTitle() {
        let app = launch()
        let title = app.buttons["Model"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.tap()

        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Cloud"].tap()
        let row = app.buttons["model-row.anyrouter/openai/gpt-5"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()

        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Model"].value as? String, "GPT-5")
    }

    func testTheInfoButtonAndTheMenuOfARowPushTheModelDetail() {
        let app = launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Cloud"].tap()
        let row = app.buttons["model-row.anyrouter/openai/gpt-5"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.buttons["model-info.anyrouter/openai/gpt-5"].tap()
        let detail = app.descendants(matching: .any)["model-detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "the info button opens the model's page")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5))
        app.choose("Details", fromMenuOf: row)
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "so does the long press menu")
    }

    func testOnDeviceListsTheSystemModelAndLocalTheDownloadedOnes() {
        let app = launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        XCTAssertTrue(app.tabsControl.waitForExistence(timeout: 5))
        app.tabsControl.buttons["On-device"].tap()
        XCTAssertTrue(app.buttons["model-row.apple/foundation"].waitForExistence(timeout: 5), "On-device lists the system model")
        XCTAssertFalse(app.buttons["model-filter"].exists, "and has no filters")
        app.tabsControl.buttons["Local"].tap()
        XCTAssertTrue(app.buttons["model-row.apple/foundation"].waitForNonExistence(timeout: 5), "Local lists only the downloaded ones")
        let browse = app.buttons["Browse models"]
        XCTAssertTrue(browse.waitForExistence(timeout: 5))
        XCTAssertTrue(browse.isHittable, "Browse models accepts a tap")
        browse.tap()
        XCTAssertTrue(app.navigationBars["Local Models"].waitForExistence(timeout: 10), "Browse models opens Local Models")
    }

    func testNotAvailableListsWhatCannotBeUsedWithReasons() {
        let app = launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Cloud"].tap()
        XCTAssertFalse(app.buttons["model-row.anyrouter/x-ai/grok-4"].exists, "a model that needs a key is not in the list")
        // The row ends the list, so on a short sheet it sits under the home indicator (run 47155288149: y=850 of 874).
        let notAvailable = app.buttons["model-picker.not-available"]
        XCTAssertTrue(notAvailable.waitForExistence(timeout: 10), "the Cloud scope has a Not available row")
        var swipes = 0
        while !notAvailable.isHittable && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(notAvailable.isHittable, "Not available is scrolled into reach after \(swipes) swipes")
        notAvailable.tap()
        let key = app.element("unavailable-row.anyrouter/x-ai/grok-4")
        XCTAssertTrue(key.waitForExistence(timeout: 5), "the Not available list opened and lists grok-4")
        XCTAssertTrue(key.label.contains("Add your own key (BYOK) for xAI"), "reason: \(key.label)")
        key.tap()
        XCTAssertTrue(app.alerts["Needs your provider key"].waitForExistence(timeout: 5), "tapping offers to add the key")
    }

    /// The Local scope lists only real blockers under Not available: a model that is not downloaded is not one (Browse
    /// models is the way to it), and the fit estimate is never one.
    func testLocalNotAvailableHasNoDownloadReason() {
        let app = launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Local"].tap()
        let notAvailable = app.buttons["model-picker.not-available"]
        if notAvailable.waitForExistence(timeout: 5) { notAvailable.tap() }
        let download = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Download first")).firstMatch
        XCTAssertFalse(download.waitForExistence(timeout: 2), "no row asks for a download")
        let tooBig = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Qwen3 14B")).firstMatch
        XCTAssertFalse(tooBig.exists, "a catalog model that is not downloaded is not listed")
    }

    /// An installed model the estimate calls too big stays in the Local scope and can be picked (-ARDemoTooBigInstalled).
    func testAnInstalledModelTheEstimateDoubtsIsPickable() {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoTooBigInstalled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Local"].tap()
        let row = app.buttons["model-row.gguf/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "it is listed with the downloaded models")
        XCTAssertTrue(row.label.contains("May not load on this"), "with a quiet line: \(row.label)")
        row.tap()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 5))
        let title = app.buttons["Model"].value as? String ?? ""
        XCTAssertTrue(title.contains("Llama 3.1"), "picking it makes it the chat's model: \(title)")
    }

    func testFreeOnlyFilterLeavesOnlyFreeRows() {
        let app = launch()
        XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
        app.buttons["Model"].tap()
        let tabs = app.tabsControl
        XCTAssertTrue(tabs.waitForExistence(timeout: 5))
        tabs.buttons["Cloud"].tap()
        XCTAssertTrue(app.buttons["model-filter"].waitForExistence(timeout: 5))
        app.buttons["model-filter"].tap()
        let free = app.switches["filter-free-only"]
        XCTAssertTrue(free.waitForExistence(timeout: 5))
        // The switch element spans the row; a tap at its center lands on the label and does not flip it (the free filter
        // was never on in screenshots 46052222870 and 46075429647).
        free.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(free.value as? String, "1", "Free only is on")
        app.buttons["Done"].tap()

        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "model-row."))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(rows.count, 0)
        for index in 0..<rows.count {
            XCTAssertTrue(rows.element(boundBy: index).label.contains("Free"), "row \(index) is not free")
        }
    }
}

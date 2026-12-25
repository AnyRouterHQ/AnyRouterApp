import XCTest

@MainActor
final class HubJourney: JourneyCase {
    /// Only in the On-Device Models list: the chat behind the iPad sheet has a banner with the downloading model's name, and a
    /// search of the whole app found that covered banner first.
    private func card(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "hub.list").firstMatch.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testBrowseInstalledDownloadingSortFilterAndSearch() {
        runPasses { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSettings(app)
            let local = button(app, containing: "On-Device Models")
            reveal(local, in: app)
            local.tap()
            let browse = button(app, containing: "Browse all models")
            reveal(browse, in: app)
            browse.tap()
            XCTAssertTrue(app.descendants(matching: .any)["hub.list"].waitForExistence(timeout: 10), "hub list")
            XCTAssertTrue(card(app, "Qwen 3.5 0.8B").waitForExistence(timeout: 5), "installed model")
            step("hub-top")
            audit(app, "hub")

            let downloading = card(app, "Gemma 3 1B")
            var tries = 0
            while !downloading.isHittable && tries < 6 { app.swipeUp(); tries += 1 }
            XCTAssertTrue(downloading.isHittable, "the downloading model is listed")
            XCTAssertTrue(app.progressIndicators.firstMatch.exists || card(app, "42%").exists, "download progress is shown")
            step("hub-download-progress")
            // Back only as far as it went: a swipe down at the top of a sheet closes it.
            for _ in 0..<tries { app.swipeDown() }

            app.buttons["hub.sort"].tap()
            let recommended = app.buttons["Recommended"]
            XCTAssertTrue(recommended.waitForExistence(timeout: 5), "sort menu opens")
            step("hub-sort-menu")
            recommended.tap()

            app.buttons["hub.filter"].tap()
            sleep(1)
            step("hub-filter-menu")
            // The open menu lies over its own button, so a tap beside the menu closes it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.4)).tap()
            XCTAssertTrue(waitGone(app.buttons["GGUF"], timeout: 5), "the filter menu closes")

            let search = app.searchFields["Search models"]
            search.tap()
            search.typeText("Llama")
            // Not `waitGone`: asking a row that has left the list whether it can be tapped outlasts the wait.
            XCTAssertTrue(card(app, "Qwen 3.5 0.8B").waitForNonExistence(timeout: 10), "non-matching model leaves the list")
            XCTAssertTrue(card(app, "Llama 3.2 1B").waitForExistence(timeout: 5), "matching model stays")
            step("hub-search-llama")
        }
    }
}

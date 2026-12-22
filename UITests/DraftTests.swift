import XCTest

@MainActor
final class DraftTests: XCTestCase {
    private let title = "Dinner with chickpeas"

    private func launch(store: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES", "-ARDemoStore", store]
        app.launch()
        return app
    }

    private func type(_ text: String, in app: XCUIApplication) {
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText(text)
    }

    private func composerShows(_ text: String, in app: XCUIApplication) -> Bool {
        let input = app.element(UITestIDs.composerInput)
        return FlowWait.until(10) { input.exists && input.value as? String == text }
    }

    private func openThread(_ app: XCUIApplication) {
        let row = app.collectionViews.staticTexts[title]
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.content"].waitForExistence(timeout: 10), "the chat opens")
    }

    func testEachChatKeepsItsDraftThroughBackNewChatAndARelaunch() {
        var app = launch(store: "fresh")
        type("Buy bread", in: app)
        openThread(app)
        XCTAssertNotEqual(app.element(UITestIDs.composerInput).value as? String, "Buy bread", "the draft belongs to the other chat")
        type("More salt", in: app)
        app.buttons["chat.new"].firstMatch.tap()
        XCTAssertTrue(composerShows("Buy bread", in: app), "the new chat still has its draft")
        app.terminate()

        app = launch(store: "keep")
        XCTAssertTrue(composerShows("Buy bread", in: app), "after a relaunch too")
        openThread(app)
        XCTAssertTrue(composerShows("More salt", in: app), "and the other chat has its own")
    }
}

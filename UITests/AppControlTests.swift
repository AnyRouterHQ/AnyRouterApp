import XCTest

/// The user asks in a chat and the app changes. The questions stay under 24 characters: more at once counts as a paste.
@MainActor
final class AppControlTests: XCTestCase {
    private func launchAndAsk(_ question: String) -> XCUIApplication {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoAppControl", "YES"])
        let input = app.element(UITestIDs.composerInput)
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText(question)
        app.buttons["Send"].tap()
        return app
    }

    func testLargerTextIsDoneAtOnceAndUndoPutsItBack() {
        let app = launchAndAsk("Make the text bigger")
        let words = app.element("app-change.words")
        XCTAssertTrue(words.waitForExistence(timeout: 15), "the reply shows what it changed")
        XCTAssertTrue(words.label.contains("Was Default, now Large"), words.label)
        XCTAssertFalse(app.element("app-change.ask").exists, "nothing was asked")

        app.element("app-change.undo").tap()
        let undone = app.descendants(matching: .any).matching(identifier: "app-change.words")
            .matching(NSPredicate(format: "label CONTAINS %@", "Back to Default")).firstMatch
        XCTAssertTrue(undone.waitForExistence(timeout: 5), "the card says that the old size is back")
        XCTAssertFalse(app.element("app-change.undo").exists, "an undone change has nothing left to undo")
    }

    func testAnotherCloudModelWaitsForAYes() {
        let app = launchAndAsk("Use a smaller model")
        let yes = app.element("app-change.ask.yes")
        XCTAssertTrue(yes.waitForExistence(timeout: 15), "a change that costs money asks first")
        XCTAssertFalse(app.element("app-change.words").exists, "nothing is changed before the answer")
        yes.tap()
        let words = app.element("app-change.words")
        XCTAssertTrue(words.waitForExistence(timeout: 15), "the yes made the change")
        XCTAssertTrue(words.label.contains("Was "), words.label)
    }

    func testANoChangesNothing() {
        let app = launchAndAsk("Use a smaller model")
        let no = app.element("app-change.ask.no")
        XCTAssertTrue(no.waitForExistence(timeout: 15))
        no.tap()
        let words = app.element("app-change.words")
        XCTAssertTrue(words.waitForExistence(timeout: 15))
        XCTAssertTrue(words.label.contains("Not changed"), words.label)
        XCTAssertFalse(app.element("app-change.undo").exists)
    }

    func testSigningOutOnlyOffersThePage() {
        let app = launchAndAsk("Please sign out")
        XCTAssertTrue(app.element("app-page.open").waitForExistence(timeout: 15), "the user does it on the page")
        XCTAssertFalse(app.element("app-change.words").exists)
    }
}

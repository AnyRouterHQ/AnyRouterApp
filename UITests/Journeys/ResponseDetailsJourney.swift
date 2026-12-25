import XCTest

@MainActor
final class ResponseDetailsJourney: JourneyCase {
    private func send(_ text: String, _ app: XCUIApplication) {
        let input = composer(app)
        input.tap()
        input.typeText(text)
        app.buttons["Send"].tap()
        XCTAssertTrue(app.replyText("This is a demo reply.").waitForExistence(timeout: 10), "demo reply")
    }

    private func setToggle(_ on: Bool, in chat: String, _ app: XCUIApplication) {
        openSettings(app)
        app.openChatSettings()
        let row = button(app, containing: "Responses")
        reveal(row, in: app)
        row.tap()
        let toggle = app.switches["settings-show-response-details"]
        reveal(toggle, in: app)
        if (toggle.value as? String == "1") != on {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", on ? "1" : "0"), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [expected], timeout: 5), .completed, "toggle did not change")
        step("toggle-\(on ? "on" : "off")")
        audit(app, "response-customization")
        // This page stands on Settings > Chat, so go back twice first. The iPad sheet has Close. The iPhone Settings
        // tab does not, and openSettings left the chat to reach the tab bar, so the chat is opened again from the list.
        app.goBack(from: "Responses", to: "Chat")
        app.goBack(from: "Chat", to: "Settings")
        let close = app.buttons["Close"]
        if close.waitForExistence(timeout: 3) {
            close.tap()
        } else {
            app.tabBars.buttons["Chats"].tap()
            let chatRow = app.collectionViews.staticTexts.matching(
                NSPredicate(format: "label == %@ OR label BEGINSWITH %@", chat, "This is a demo reply")).firstMatch
            XCTAssertTrue(chatRow.waitForExistence(timeout: 10), "the chat is listed")
            chatRow.tap()
            XCTAssertTrue(app.replyText("This is a demo reply.").waitForExistence(timeout: 10), "the chat is open again")
        }
        sleep(1)
    }

    /// Opens the reply's menu, looks for Details, and closes the menu again.
    private func menuOffersDetails(_ app: XCUIApplication) -> Bool {
        let more = app.buttons["reply.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "the reply has its menu")
        more.tap()
        // By label: iOS 27 does not pass a menu item's identifier on.
        let share = app.buttons["Share"]
        XCTAssertTrue(share.waitForExistence(timeout: 5), "the menu opens")
        let offers = app.buttons["Details"].exists
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(share.waitForNonExistence(timeout: 10), "the menu closes")
        return offers
    }

    func testResponseDetailsToggleShowsHidesAndPersists() {
        runPasses { app, pass in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            send("Hello there", app)
            XCTAssertTrue(menuOffersDetails(app), "a reply offers its details by default")
            step("details-default-on")

            setToggle(false, in: "Hello there", app)
            XCTAssertFalse(menuOffersDetails(app), "turning the toggle off takes the details away at once")
            step("details-hidden")
            app.terminate()

            let relaunched = launch(pass.launchArguments, keepSettings: true)
            XCTAssertTrue(relaunched.buttons["Model"].waitForExistence(timeout: 15))
            send("Hello again", relaunched)
            sleep(1)
            XCTAssertFalse(menuOffersDetails(relaunched), "the choice survives a relaunch")
            step("relaunch-details-still-hidden")

            setToggle(true, in: "Hello again", relaunched)
            XCTAssertTrue(menuOffersDetails(relaunched), "turning it back on brings the details back")
            step("details-back-on")
        }
    }
}

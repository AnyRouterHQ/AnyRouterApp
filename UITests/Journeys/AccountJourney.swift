import XCTest

@MainActor
final class AccountJourney: JourneyCase {
    func testDeleteAccountAsksFirstThenSignsOut() {
        runPasses([.light, .dark]) { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSettings(app)
            let menu = app.buttons["account-menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10), "signed in, the account card has its options menu")
            step("account-signed-in")
            audit(app, "account-signed-in")

            menu.tap()
            let delete = app.buttons["account.delete"]
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "the menu offers Delete Account")
            step("account-menu")
            delete.tap()

            // The menu item and the dialog's button share a label. The item has its own id, so exclude it.
            let confirm = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR (label == %@ AND identifier != %@)",
                "account.delete.confirm", "Delete Account", "account.delete")).firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), "deleting asks first")
            step("delete-confirmation")
            confirm.tap()

            XCTAssertTrue(app.buttons["Sign in with AnyRouter"].waitForExistence(timeout: 10), "after deleting, the card offers Sign in again")
            XCTAssertFalse(app.buttons["account-menu"].exists, "the account menu is gone")
            step("signed-out-after-delete")
            audit(app, "signed-out-after-delete")
        }
    }
}

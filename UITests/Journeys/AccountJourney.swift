import XCTest

@MainActor
final class AccountJourney: JourneyCase {
    func testDeleteAccountAsksFirstThenSignsOut() {
        runPasses([.light, .dark]) { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSettings(app)
            let row = app.buttons["account.row"]
            XCTAssertTrue(row.waitForExistence(timeout: 10), "signed in, the account row is there")
            step("account-signed-in")
            audit(app, "account-signed-in")

            row.tap()
            let delete = app.buttons["account.delete"]
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "the account page offers Delete Account")
            step("account-page")
            audit(app, "account-page")
            reveal(delete, in: app)
            delete.tap()

            // The row and the dialog's button share a label. The row has its own id, so exclude it.
            let confirm = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR (label == %@ AND identifier != %@)",
                "account.delete.confirm", "Delete Account", "account.delete")).firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), "deleting asks first")
            step("delete-confirmation")
            confirm.tap()

            XCTAssertTrue(app.buttons["Sign in with AnyRouter"].waitForExistence(timeout: 10), "after deleting, the card offers Sign in again")
            XCTAssertFalse(app.buttons["account.row"].exists, "the account row is gone")
            step("signed-out-after-delete")
            audit(app, "signed-out-after-delete")
        }
    }
}

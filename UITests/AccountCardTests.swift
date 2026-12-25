import XCTest

/// The account card at the top of Settings, signed out (`-ARDemoSignedOut YES`): it offers Sign in and Create account,
/// signing in swaps it for the row of the account page, and Sign Out there brings the prompt back.
@MainActor
final class AccountCardTests: XCTestCase {
    func testSigningInAndOutSwapsTheCard() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoSignedOut", "YES"])
        app.showSettings()
        let signIn = app.buttons["Sign in with AnyRouter"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 10), "signed out, the card offers Sign in")
        XCTAssertTrue(app.buttons["Create account"].exists, "and Create account")
        XCTAssertFalse(app.buttons["account.row"].exists, "there is no account row yet")

        signIn.tap()
        let row = app.buttons["account.row"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "signed in, the row opens the account page")
        XCTAssertTrue(signIn.waitForNonExistence(timeout: 5), "the sign-in prompt is gone")
        XCTAssertFalse(app.buttons["account.delete"].exists, "Delete Account is not on the root")

        row.tap()
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 10), "the account page opened")
        let signOut = app.buttons["account.sign-out"]
        app.scrollPage(under: app.navigationBars["Account"], until: app.buttons["account.delete"])
        XCTAssertTrue(signOut.exists, "the page offers Sign Out")
        // App Review 5.1.1(v): an app that creates accounts lets the person delete theirs from inside it.
        XCTAssertTrue(app.buttons["account.delete"].exists, "the account page offers Delete Account")
        signOut.tap()
        XCTAssertTrue(app.buttons["Sign in with AnyRouter"].waitForExistence(timeout: 10), "signing out leaves the page and brings the prompt back")
    }
}

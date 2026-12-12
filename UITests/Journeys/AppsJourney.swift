import UIKit
import XCTest

@MainActor
final class AppsJourney: JourneyCase {
    func testOpenAppsFromTheSidebar() {
        runPasses { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSidebar(app)
            // appsEntry lives in SidebarSupport.swift, which the journeys target does not compile.
            let row = UIDevice.current.userInterfaceIdiom == .phone ? app.tabBars.buttons["Apps"] : app.buttons["sidebar-apps"]
            reveal(row, in: app)
            row.tap()
            XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10), "Apps opens")
            XCTAssertTrue(app.buttons["apps-tile-email-triage"].waitForExistence(timeout: 5), "tiles are listed")
            step("apps-list")
            audit(app, "apps")
        }
    }
}

import UIKit
import XCTest

@MainActor
final class AppsJourney: JourneyCase {
    func testOpenAppsFromTheSidebar() {
        runPasses { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSidebar(app)
            // SidebarSupport.swift is not compiled in the journeys target.
            if UIDevice.current.userInterfaceIdiom == .phone {
                app.buttons["topbar.menu"].tap()
                app.buttons["menu.apps"].tap()
            } else {
                let row = app.buttons["sidebar-apps"]
                reveal(row, in: app)
                row.tap()
            }
            XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10), "Apps opens")
            step("apps-list")
            audit(app, "apps")
            // The list builds its rows as they scroll in, and at large text the Decide section starts below the first screen.
            let tile = app.buttons["apps-tile-email-triage"]
            var swipes = 0
            while !tile.exists && swipes < 8 {
                app.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(tile.waitForExistence(timeout: 5), "tiles are listed")
            step("apps-decide-tiles")
        }
    }
}

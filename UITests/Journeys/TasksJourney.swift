import UIKit
import XCTest

@MainActor
final class TasksJourney: JourneyCase {
    func testAnswerATaskAndAddOne() {
        runPasses { app, _ in
            XCTAssertTrue(app.buttons["Model"].waitForExistence(timeout: 15))
            openSidebar(app)
            let entry = UIDevice.current.userInterfaceIdiom == .phone ? app.tabBars.buttons["Tasks"] : app.buttons["sidebar-tasks"]
            reveal(entry, in: app)
            entry.tap()
            XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 10), "Tasks opens")
            let lunch = app.buttons["tasks.row.demo-task-lunch"]
            XCTAssertTrue(lunch.waitForExistence(timeout: 5), "the task that asks something is listed")
            XCTAssertTrue(lunch.label.contains("Needs input"), "the state is in words")
            step("tasks-list")
            audit(app, "tasks")

            lunch.tap()
            let status = app.descendants(matching: .any)["task.status"]
            XCTAssertTrue(status.waitForExistence(timeout: 5), "its page opens")
            step("tasks-page")
            audit(app, "task-page")
            write("Two of us", in: app)
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Done'"), object: status)
            XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 15), .completed, "the bot goes on with the answer")
            step("tasks-answered")

            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 5), "Back leads to the list")
            write("Find a quiet cafe", in: app)
            XCTAssertTrue(button(app, containing: "Find a quiet cafe").waitForExistence(timeout: 10), "the new task is in the list")
            step("tasks-added")
        }
    }

    private func write(_ text: String, in app: XCUIApplication) {
        // The list keeps its field while a page is over it.
        let fields = app.descendants(matching: .any).matching(identifier: "task-field.input").allElementsBoundByIndex
        guard let field = fields.first(where: { isOnScreen(app, $0) }) else { return fail(app, "tasks-no-field", "no field for a task") }
        field.tap()
        field.typeText(text)
        app.buttons["task-field.send"].firstMatch.tap()
    }
}

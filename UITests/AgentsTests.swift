import UIKit
import XCTest

extension XCUIApplication {
    /// The row that opens Agents. iPhone: first in the Apps tab. iPad: above Apps in the sidebar.
    func showAgents() {
        let apps = appsEntry
        revealSidebar(whenVisible: apps)
        if UIDevice.current.userInterfaceIdiom == .phone { apps.tap() }
        let row = buttons["sidebar-agents"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the Agents row is listed")
        row.tap()
        XCTAssertTrue(navigationBars["Agents"].waitForExistence(timeout: 10), "Agents opens")
    }

    /// `name` is the title of the page.
    func showAgent(_ id: String, _ name: String) {
        let row = element("agents.row." + id)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is listed")
        row.tap()
        XCTAssertTrue(navigationBars[name].waitForExistence(timeout: 10), "the page of \(name) opens")
    }
}

@MainActor
final class AgentsTests: XCTestCase {
    private let news = "demo-agent-news"
    private let trip = "demo-agent-trip"
    private let reading = "demo-agent-reading"
    private let prices = "demo-agent-prices"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func scroll(_ app: XCUIApplication, on page: String, to id: String) -> XCUIElement {
        let element = app.element(id)
        app.scrollPage(under: app.navigationBars[page], until: element)
        XCTAssertTrue(element.isHittable, "\(id) is reachable on \(page)")
        return element
    }

    func testTheListSaysWhatEachAgentDoesAndPutsTheWaitingOneFirst() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        let words = [trip: "Waiting for your approval", news: "Next:", prices: "Last run failed", reading: "Paused"]
        for (id, text) in words {
            let row = app.element("agents.row." + id)
            XCTAssertTrue(row.waitForExistence(timeout: 10), "\(id) is listed")
            XCTAssertTrue(app.words(of: row).contains(text), "\(id) says \(text), not \(app.words(of: row))")
        }
        for id in [news, prices, reading] {
            XCTAssertLessThan(
                app.element("agents.row." + trip).frame.minY, app.element("agents.row." + id).frame.minY,
                "the agent that needs an answer is above \(id)")
        }
    }

    func testAnAgentThatWaitsOpensItsChatToBeAnswered() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(trip, "Trip planner")
        XCTAssertTrue(app.labelled(containing: "Wants to set an alarm").waitForExistence(timeout: 5), "the page says what it waits for")
        XCTAssertFalse(app.element("agent.run-now").isEnabled, "a run cannot start before this device can run agents")
        app.element("agent.review").tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 10), "Review goes to the chat")
        XCTAssertFalse(app.element("agent.page").exists, "the Agents sheet is closed")
    }

    func testAPausedAgentCanBeResumed() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(reading, "Reading list")
        XCTAssertTrue(app.words(of: app.element("agent.status")).contains("Paused"))
        app.element("agent.menu").tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(
            FlowWait.until { app.words(of: app.element("agent.status")).contains("Next:") },
            "a resumed agent says when it runs next")
    }

    func testANewAgentNeedsAGoalAndOpensOnItsPage() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.new").tap()
        let name = app.element("agent-form.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "the form opens")
        let save = app.element("agent-form.save")
        name.tap()
        name.typeText("Plant helper")
        XCTAssertFalse(save.isEnabled, "an agent without a goal has nothing to do")
        let goal = app.element("agent-form.goal")
        goal.tap()
        goal.typeText("Keep my plants alive")
        XCTAssertTrue(FlowWait.until { save.isEnabled })
        save.tap()
        XCTAssertTrue(app.navigationBars["Plant helper"].waitForExistence(timeout: 10), "the new agent opens")
        app.goBack(from: "Plant helper", to: "Agents")
        XCTAssertTrue(app.labelled(containing: "Plant helper").waitForExistence(timeout: 5), "the new agent is listed")
    }

    func testAScheduleAndAMemoryCanBeAdded() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(trip, "Trip planner")
        scroll(app, on: "Trip planner", to: "agent.schedules.add").tap()
        let prompt = app.element("schedule-form.prompt")
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "the schedule form opens")
        XCTAssertFalse(app.element("schedule-form.save").isEnabled, "a schedule needs something to do")
        prompt.tap()
        prompt.typeText("Look for cheaper flights")
        app.element("schedule-form.save").tap()
        XCTAssertTrue(app.labelled(containing: "Look for cheaper flights").waitForExistence(timeout: 5), "the schedule is listed")

        scroll(app, on: "Trip planner", to: "agent.memory").tap()
        XCTAssertTrue(app.navigationBars["Memory"].waitForExistence(timeout: 5))
        app.element("agent-memory.add").tap()
        let own = app.buttons["For This Agent"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        own.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "an alert asks what to remember")
        field.typeText("No flights before nine")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.labelled(containing: "No flights before nine").waitForExistence(timeout: 5), "the memory is listed")
    }

    func testTurningSavingOffAsksAboutTheCopyOnAnyRouter() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(news, "Morning news")
        let saving = scroll(app, on: "Morning news", to: "agent.saving")
        XCTAssertEqual(saving.value as? String, "1", "Morning news is saved")
        saving.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let keep = app.buttons["Keep the Copy"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "it asks before anything changes")
        XCTAssertTrue(app.buttons["Delete the Copy"].exists)
        XCTAssertEqual(saving.value as? String, "1", "the switch waits for the answer")
        keep.tap()
        XCTAssertTrue(FlowWait.until { saving.value as? String == "0" }, "saving is off")
    }
}

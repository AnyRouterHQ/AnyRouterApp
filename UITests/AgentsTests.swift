import UIKit
import XCTest

extension XCUIApplication {
    /// iPhone: the Bots row of the root menu. iPad: the row above Apps in the sidebar.
    func showAgents() {
        if UIDevice.current.userInterfaceIdiom == .phone {
            openRootMenu()
            let entry = buttons["menu.bots"]
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "the menu lists Bots")
            entry.tap()
        } else {
            let entry = buttons["sidebar-agents"]
            revealSidebar(whenVisible: entry)
            entry.tap()
        }
        XCTAssertTrue(navigationBars["Bots"].waitForExistence(timeout: 10), "Bots opens")
    }

    /// Picks what the plus of the Bots list makes.
    func newInBots(_ title: String) {
        element("agents.new").tap()
        let choice = buttons[title].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "the plus offers \(title)")
        choice.tap()
    }

    /// A tap on the face of a bot opens its page. `name` is the title of the page.
    func showAgent(_ id: String, _ name: String) {
        let face = element("agents.face." + id)
        XCTAssertTrue(face.waitForExistence(timeout: 10), "\(name) is listed")
        face.tap()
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

    func testAPressOnTheBotsMenuRowListsTheBotsAndOpensOne() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "iPad has the quick list on the sidebar row")
        let app = XCUIApplication.launchedOnDemoData()
        app.openRootMenu()
        let row = app.buttons["menu.bots"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the menu lists Bots")
        row.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["New Bot"].firstMatch.waitForExistence(timeout: 5), "the quick list opens")
        let news = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Morning news")).firstMatch
        XCTAssertTrue(news.exists, "it lists the bots")
        news.tap()
        let header = app.element("chat.bot")
        XCTAssertTrue(header.waitForExistence(timeout: 10), "a pick opens that bot's chat")
        XCTAssertTrue(app.words(of: header).contains("Morning news"), "not \(app.words(of: header))")
    }

    func testTheListSaysWhatEachAgentDoesAndPutsTheWaitingOneFirst() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        let words = [trip: "Needs your OK: Set an alarm", news: "Three new stories", prices: "no credit left", reading: "Paused"]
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

    func testATapOnABotOpensItsChatAndBackGoesToTheList() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.element("agents.row." + news).tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 10), "the chat opens")
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Bots"].waitForExistence(timeout: 5), "Back leads to the bots and not to the chats")
    }

    func testAnAgentThatWaitsIsAnsweredInItsChat() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(trip, "Trip planner")
        XCTAssertTrue(app.labelled(containing: "Set an alarm").waitForExistence(timeout: 5), "the page says what it waits for")
        XCTAssertFalse(app.element("agent.run-now").isEnabled, "a run cannot start before this device can run agents")
        app.element("agent.review").tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 10), "the question is answered in the chat")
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

    func testABotIsMadeFromOneSentenceAndItsChatOpens() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.newInBots("New Bot")
        let sentence = app.element("new-bot.sentence")
        XCTAssertTrue(sentence.waitForExistence(timeout: 10), "the form opens")
        XCTAssertFalse(app.element("new-bot.next").isEnabled, "a bot needs something to do")
        sentence.tap()
        sentence.typeText("Every Monday at 10, water plants")
        app.element("new-bot.next").tap()
        let name = app.element("agent-form.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "a page shows what was understood")
        XCTAssertEqual(name.value as? String, "Water plants")
        let meaning = app.element("new-bot.meaning")
        app.scrollPage(under: app.navigationBars["Check Your Bot"], until: meaning)
        XCTAssertTrue(app.words(of: meaning).contains("1 run a week"), "it says what the schedule means before anything runs")
        app.element("new-bot.create").tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 15), "the chat of the new bot opens")
    }

    func testABotCanBeDuplicatedFromALongPress() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        let row = app.element("agents.row." + prices)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1)
        let duplicate = app.buttons["Duplicate"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 5), "a long press lists what can be done")
        duplicate.tap()
        XCTAssertTrue(app.navigationBars["Price watch 2"].waitForExistence(timeout: 10), "the copy opens")
    }

    func testAScheduleAndAMemoryCanBeAdded() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(trip, "Trip planner")
        scroll(app, on: "Trip planner", to: "agent.schedules").tap()
        let add = app.element("agent.schedules.add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "the schedules have a page")
        add.tap()
        let prompt = app.element("schedule-form.prompt")
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "the schedule form opens")
        // Save is drawn as disabled, but the first element with its identifier says that it is enabled (verify-ui
        // 51218726776). So this taps it: an enabled one would save, or say why it cannot.
        app.element("schedule-form.save").tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "a schedule needs something to do")
        XCTAssertTrue(prompt.exists, "the form stays open")
        prompt.tap()
        prompt.typeText("Look for cheaper flights")
        app.element("schedule-form.save").tap()
        let isOn = app.switches["Look for cheaper flights"]
        XCTAssertTrue(isOn.waitForExistence(timeout: 5), "the schedule is listed")
        XCTAssertTrue(FlowWait.until { isOn.value as? String == "1" }, "it is on once the form is gone")
        app.goBack(from: "When It Runs", to: "Trip planner")

        scroll(app, on: "Trip planner", to: "agent.memory").tap()
        XCTAssertTrue(app.navigationBars["Memory"].waitForExistence(timeout: 5))
        app.element("agent-memory.add").tap()
        let own = app.buttons["For This Bot"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        own.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "an alert asks what to remember")
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the field has the keyboard without a tap")
        field.typeText("No flights before nine")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.labelled(containing: "No flights before nine").waitForExistence(timeout: 5), "the memory is listed")
    }

    func testTurningAScheduleOnSaysHowOftenItRuns() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(news, "Morning news")
        scroll(app, on: "Morning news", to: "agent.schedules").tap()
        let toggle = app.element("agent.schedule.switch.demo-schedule-news")
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(app.flipSwitch(toggle), "off needs no question")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let turnOn = app.alerts.buttons["Turn On"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 5), "it asks before anything runs")
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "1 run a day")).firstMatch.exists)
        XCTAssertEqual(toggle.value as? String, "0", "the switch waits for the answer")
        app.answer("Turn On")
        XCTAssertTrue(FlowWait.until { toggle.value as? String == "1" }, "the schedule is on")
    }

    func testTurningSavingOffAsksAboutTheCopyOnAnyRouter() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.showAgent(news, "Morning news")
        scroll(app, on: "Morning news", to: "agent.setup").tap()
        XCTAssertTrue(app.navigationBars["Setup"].waitForExistence(timeout: 10))
        let saving = scroll(app, on: "Setup", to: "agent.saving")
        XCTAssertEqual(saving.value as? String, "1", "Morning news is saved")
        saving.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let keep = app.buttons["Keep the Copy"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "it asks before anything changes")
        XCTAssertTrue(app.buttons["Delete the Copy"].exists)
        XCTAssertEqual(saving.value as? String, "1", "the switch waits for the answer")
        app.answer("Keep the Copy")
        XCTAssertTrue(FlowWait.until { saving.value as? String == "0" }, "saving is off")
    }
}

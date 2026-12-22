import XCTest

extension XCUIApplication {
    /// The chat of the channel in the demo data. Its last request ended with the app, so its plan is on screen.
    func openDemoChannel() {
        let row = element("channels.row.demo-channel-trip")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the channel is in the list of bots")
        row.tap()
        XCTAssertTrue(element(UITestIDs.composerInput).waitForExistence(timeout: 10), "the chat of the channel opens")
    }
}

@MainActor
final class ChannelsTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func ask(_ text: String, _ app: XCUIApplication) {
        let field = app.element(UITestIDs.composerInput)
        field.tap()
        field.typeText(text)
        app.element(UITestIDs.composerAction).tap()
    }

    func testAChannelIsMadeInTwoStepsAndItsChatOpens() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.newInBots("New Channel")
        let topic = app.element("new-channel.topic")
        XCTAssertTrue(topic.waitForExistence(timeout: 10), "the form opens")
        XCTAssertFalse(app.element("new-channel.next").isEnabled, "a channel needs a topic")
        topic.tap()
        topic.typeText("Garden plans")
        app.element("new-channel.next").tap()
        let name = app.element("new-channel.name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "a page asks who works on it")
        XCTAssertEqual(name.value as? String, "Garden plans")
        XCTAssertFalse(app.element("new-channel.create").isEnabled, "a channel needs two bots")
        for id in ["demo-agent-news", "demo-agent-trip"] {
            let bot = app.element("channel.choose." + id)
            app.scrollPage(under: app.navigationBars["Check Your Channel"], until: bot)
            bot.tap()
        }
        XCTAssertTrue(FlowWait.until { app.element("new-channel.create").isEnabled }, "two bots are enough")
        app.element("new-channel.create").tap()
        XCTAssertTrue(app.element("channel.hello").waitForExistence(timeout: 15), "the chat of the new channel says how it works")
    }

    func testOneQuestionGetsOneAnswerWithTheWorkFoldedAway() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.openDemoChannel()
        ask("Where do we eat?", app)
        XCTAssertTrue(app.labelled(containing: "This is a demo reply").waitForExistence(timeout: 20), "the lead answers")
        XCTAssertTrue(app.labelled(containing: "Morning news helped").waitForExistence(timeout: 10), "one line has the work of the others")
    }

    func testAStepOfThePlanOpensTheWorkOfItsBot() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.openDemoChannel()
        let step = app.element("channel.step")
        XCTAssertTrue(step.waitForExistence(timeout: 10), "the plan has a step that is done")
        step.tap()
        XCTAssertTrue(app.navigationBars["Morning news’s Work"].waitForExistence(timeout: 10), "the work of the bot opens")
        XCTAssertTrue(app.words(of: app.element("channel-work.asked")).contains("weather"), "it says what the bot was asked")
        XCTAssertTrue(app.labelled(containing: "15 to 23 degrees").exists, "it shows what the bot found")
    }

    func testStopEndsTheWorkOfAllBots() {
        let app = XCUIApplication.launchedOnDemoData(extra: ["-ARDemoStream", "1000@20"])
        app.showAgents()
        app.openDemoChannel()
        ask("Where do we eat?", app)
        let stop = app.buttons["Stop"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the work can be stopped")
        stop.tap()
        let stopped = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'channel.plan.title' AND label == 'Stopped'")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout: 10), "the plan says that it was stopped")
        XCTAssertTrue(FlowWait.until { !stop.exists }, "nothing goes on")
    }

    func testWorkThatEndedWithTheAppGoesOnWhenTheUserSaysSo() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        app.openDemoChannel()
        app.element("channel.plan.continue").tap()
        XCTAssertTrue(app.labelled(containing: "This is a demo reply").waitForExistence(timeout: 20), "the answer that was missing comes")
    }

    func testAChannelIsPausedFromALongPress() {
        let app = XCUIApplication.launchedOnDemoData()
        app.showAgents()
        let row = app.element("channels.row.demo-channel-trip")
        app.choose("Pause", fromMenuOf: row)
        XCTAssertTrue(FlowWait.until { app.words(of: row).contains("Paused") }, "the row says that it is paused")
        app.openPausedDemoChannel()
        XCTAssertTrue(app.element("channel.notice").waitForExistence(timeout: 10), "the chat offers to go on")
        app.element("channel.notice.action").tap()
        XCTAssertTrue(app.element(UITestIDs.composerInput).waitForExistence(timeout: 10), "a resumed channel takes messages")
    }
}

private extension XCUIApplication {
    /// Without the composer, which a paused channel has not.
    func openPausedDemoChannel() { element("channels.row.demo-channel-trip").tap() }
}

import Foundation
import Testing
@testable import AnyRouter

struct AgentTaskLogicTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(
        _ id: String, _ state: AgentTaskState, bot: String = "a", steps: [AgentTaskStep] = [], detail: String? = nil, ago: Double = 0,
        isElsewhere: Bool = false
    ) -> AgentTaskItem {
        AgentTaskItem(
            id: id, target: .task(id), agentID: bot, botName: "Scout", title: "Lunch", state: state, steps: steps, detail: detail,
            date: now.addingTimeInterval(-ago), isElsewhere: isElsewhere)
    }

    private let half = [AgentTaskStep(title: "Find", isDone: true), AgentTaskStep(title: "Compare", isDone: false)]

    @Test(arguments: [
        (AgentTaskFacts(isLive: true, isWaiting: true, run: .running), .needsApproval),
        (AgentTaskFacts(isLive: true, run: .running, wasInterrupted: true), .working),
        (AgentTaskFacts(run: .failed, failure: .outOfTime), .appClosed),
        (AgentTaskFacts(run: .failed, failure: .other, wasInterrupted: true), .appClosed),
        (AgentTaskFacts(run: .failed, failure: .noCredit), .failed),
        (AgentTaskFacts(run: .cancelled), .stopped),
        (AgentTaskFacts(run: .cancelled, wasInterrupted: true), .stopped),
        (AgentTaskFacts(run: .waitingApproval), .stopped),
        (AgentTaskFacts(), .stopped),
        (AgentTaskFacts(isAnswered: true), .done),
        (AgentTaskFacts(run: .done), .done),
        (AgentTaskFacts(run: .done, flag: .question), .needsInput),
        (AgentTaskFacts(run: .done, flag: .review), .review),
        (AgentTaskFacts(run: .failed, failure: .offline, flag: .review), .failed),
    ] as [(AgentTaskFacts, AgentTaskState)])
    func theStateComesFromTheNewestReply(facts: AgentTaskFacts, state: AgentTaskState) {
        #expect(AgentTaskLogic.state(facts) == state)
    }

    @Test func everyStateHasAPlaceWordsAndASymbol() {
        let states: [AgentTaskState] = [.working, .needsApproval, .needsInput, .review, .stopped, .appClosed, .failed, .done]
        #expect(Set(states.map(AgentTaskLogic.title)).count == states.count)
        #expect(states.allSatisfy { !AgentTaskLogic.symbol($0).isEmpty })
        #expect(states.map(AgentTaskLogic.group) == [.running, .needsYou, .needsYou, .review, .done, .needsYou, .done, .done])
        #expect(states.filter(AgentTaskLogic.canContinue) == [.stopped, .appClosed, .failed])
        #expect(states.filter(AgentTaskLogic.canStop) == [.working, .needsApproval])
        #expect(AgentTaskGroup.allCases.map(\.title) == ["Ready for review", "Needs input", "Working", "Resolved"])
        #expect(AgentTaskGroup.allCases.filter(\.needsAttention) == [.review, .needsYou])
    }

    @Test func aLineSaysTheStateAndWhatComesNext() {
        #expect(AgentTaskLogic.line(item("1", .working, steps: half)) == "Working · Compare")
        #expect(AgentTaskLogic.line(item("1", .working)) == "Working")
        #expect(AgentTaskLogic.line(item("1", .needsInput, steps: half, detail: "Which\nday?")) == "Needs input · Which day?")
        #expect(AgentTaskLogic.line(item("1", .appClosed, steps: half)) == "Stopped when the app closed")
        #expect(AgentTaskLogic.line(item("1", .needsApproval, isElsewhere: true)) == "Waits on another device")
    }

    @Test func theRingFillsBySteps() {
        #expect(AgentTaskLogic.fraction(.working, steps: half) == 0.5 && AgentTaskLogic.fraction(.done, steps: half) == 1)
        #expect(AgentTaskLogic.fraction(.working, steps: []) == 0)
        #expect(AgentTaskLogic.progress(half) == "1 of 2 steps done" && AgentTaskLogic.progress([]) == nil)
    }

    @Test func whatNeedsTheUserComesFirstAndThenTheNewest() {
        let all = [
            item("old", .done, ago: 90), item("new", .done, bot: "b", ago: 5), item("ask", .needsInput, ago: 99), item("run", .working),
            item("away", .needsApproval, ago: 3, isElsewhere: true),
        ]
        let sections = AgentTaskLogic.sections(all)
        #expect(sections.map(\.id) == ["needsYou", "running", "done"])
        #expect(sections.map { $0.items.map(\.id) } == [["ask"], ["run", "away"], ["new", "old"]])
        #expect(AgentTaskLogic.sections(all, of: "b").map { $0.items.map(\.id) } == [["new"]], "an empty group is left out")
    }

    @Test func todayKeepsWhatIsOpenAndDropsOnlyWhatEndedEarlier() {
        let week: Double = 7 * 86_400
        #expect(AgentTaskLogic.isForToday(item("1", .done), now: now))
        for state in [AgentTaskState.done, .failed, .stopped] {
            #expect(!AgentTaskLogic.isForToday(item("1", state, ago: week), now: now))
        }
        for state in [AgentTaskState.needsInput, .needsApproval, .review, .appClosed, .working] {
            #expect(AgentTaskLogic.isForToday(item("1", state, ago: week), now: now), "the badge counts it, or it still runs")
        }
    }

    @Test func onlyOneThingThatWasMadeIsShown() {
        let made = AgentTaskItem.Made(artifactID: UUID(), title: "List", kind: "Page", symbol: "globe")
        #expect(AgentTaskLogic.more([made]) == nil && AgentTaskLogic.more([made, made, made]) == "2 more")
    }

    @Test func theAgeIsShort() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.locale = Locale(identifier: "en_US")
        func age(_ seconds: Double) -> String {
            AgentTaskLogic.age(now.addingTimeInterval(-seconds), now: now, calendar: calendar, locale: Locale(identifier: "en_US"))
        }
        #expect(age(5) == "Now" && age(180).hasPrefix("3") && age(7_300).hasPrefix("2"))
        #expect(!age(86_400 * 3).isEmpty)
    }

    @Test func aTitleIsShort() {
        #expect(AgentTaskLogic.title(ofTask: "Find lunch\nfor eight") == "Find lunch")
    }

    @Test func theFieldSaysWhatItIsFor() {
        #expect(AgentTaskLogic.prompt(.needsInput, botName: "Scout") == "Answer Scout")
        #expect(AgentTaskLogic.prompt(.review, botName: "Scout") == "Ask for changes")
        #expect(AgentTaskLogic.prompt(.done, botName: "Scout") == "Message Scout")
        #expect(AgentTaskLogic.isBlank(" \n") && !AgentTaskLogic.isBlank("a"))
    }

    @MainActor
    @Test func aPausedBotIsNotOfferedFirst() {
        let paused = AgentInstanceRecord(id: "p", name: "P"), active = AgentInstanceRecord(id: "a", name: "A")
        paused.status = .paused
        #expect(AgentTaskLogic.bot(for: nil, among: [paused, active])?.id == "a")
        #expect(AgentTaskLogic.bot(for: "p", among: [paused, active])?.id == "p")
        #expect(AgentTaskLogic.bot(for: "gone", among: [paused])?.id == "p" && AgentTaskLogic.bot(for: nil, among: []) == nil)
    }

    // MARK: - What the bot says and reads

    @Test func theBotSetsStepsAQuestionOrAReview() throws {
        func update(_ json: String) throws -> AgentTaskLogic.Update {
            try AgentTaskLogic.update(from: try #require(JSONValue.parse(json)))
        }
        let steps = try update(#"{"steps":[{"title":" Find\n places ","done":true},{"title":"Compare"}]}"#)
        #expect(steps.steps == [AgentTaskStep(title: "Find places", isDone: true), AgentTaskStep(title: "Compare", isDone: false)])
        #expect(steps.flag == nil)
        let question = try update(#"{"question":"Which day?","review":true}"#)
        #expect(question.flag == .question && question.question == "Which day?" && question.steps == nil)
        #expect(try update(#"{"review":true}"#).flag == .review)
        let many = #"{"steps":["# + Array(repeating: #"{"title":"x"}"#, count: 9).joined(separator: ",") + "]}"
        for wrong in ["{}", #"{"steps":[{"done":true}]}"#, #"{"question":" "}"#, many] {
            #expect(throws: BuiltInToolError.self) { try update(wrong) }
        }
    }

    @Test func theNoteSaysHowEachTaskGoes() throws {
        #expect(AgentTaskLogic.note([]) == nil)
        let note = try #require(AgentTaskLogic.note([item("1", .working, steps: half), item("2", .done)]))
        #expect(note.hasPrefix(AgentTaskLogic.noteHeading))
        #expect(note.contains("- “Lunch”: Working · Compare, 1 of 2 steps done\n- “Lunch”: Done"))
        let long = try #require(AgentTaskLogic.note((0..<9).map { item("\($0)", .done) }))
        #expect(long.split(separator: "\n").count == AgentTaskLogic.shownInNote + 1)
    }
}

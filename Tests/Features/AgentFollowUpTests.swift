import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The follow-ups that a bot plans for itself, and every limit on them.
@MainActor
struct AgentFollowUpTests {
    private let utc = TimeZone(identifier: "UTC") ?? .gmt
    private let halfAnHour = JSONValue.object(["what": .string("Check the reply"), "in_minutes": .number(30)])

    private func plan(
        _ rig: AgentRig, _ agent: AgentInstanceRecord, _ arguments: JSONValue? = nil, from replyID: UUID = UUID()
    ) throws -> String {
        try rig.store.planFollowUp(arguments ?? halfAnHour, for: agent.id, from: replyID, timeZone: utc)
    }

    private func followUp(_ what: String = "Check https://example.com/reply", id: String = "c1") -> AgentStepScript.Step {
        .call("plan_follow_up", #"{"what":"\#(what)","in_minutes":30}"#, id: id)
    }

    // MARK: - The mark

    @Test func theIdOfAFollowUpIsAUUIDThatNoOtherScheduleHas() throws {
        let reply = UUID()
        let id = AgentFollowUpLogic.id(for: reply)
        #expect(UUID(uuidString: id) != nil && id == AgentFollowUpLogic.id(for: reply) && id != AgentFollowUpLogic.id(for: UUID()))
        #expect(AgentFollowUpLogic.isFollowUp(id))
        #expect(!AgentFollowUpLogic.isFollowUp(UUID().uuidString.lowercased()))
        #expect(!AgentFollowUpLogic.isFollowUp("f0110f00-1234-4abc-8def-0123456789ab"), "a random id starts so by chance")
    }

    // MARK: - What the tool takes

    @Test func aTimeIsTakenInMinutesOrAsALocalTime() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let later = try AgentFollowUpLogic.order(from: halfAnHour, now: now, timeZone: utc)
        #expect(later.prompt == "Check the reply" && later.date == now.addingTimeInterval(1_800))
        let zone = try #require(TimeZone(secondsFromGMT: 2 * 3_600))
        let day = try #require(AgentFollowUpLogic.date("2027-01-20 09:00", timeZone: zone))
        #expect(AgentFollowUpLogic.text(day, timeZone: utc) == "2027-01-20 07:00")
        #expect(AgentFollowUpLogic.date("2027-01-20T09:00:00", timeZone: zone) == day)
        #expect(AgentFollowUpLogic.date("2027-01-20T07:00Z", timeZone: zone) == day)
        #expect(AgentFollowUpLogic.date("2027-01-20T07:00:00+00:00", timeZone: zone) == day)
        #expect(AgentFollowUpLogic.date("tomorrow", timeZone: zone) == nil)
        let named = JSONValue.object(["what": .string("Look"), "at": .string("2027-01-20T09:00")])
        #expect(try AgentFollowUpLogic.order(from: named, now: day.addingTimeInterval(-3_600), timeZone: zone).date == day)
    }

    @Test(arguments: [14, 30 * 24 * 60 + 1, -5] as [Double])
    func aTimeTooSoonOrTooFarIsRefusedAndSaysWhatTimeItIs(minutes: Double) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let arguments = JSONValue.object(["what": .string("Look"), "in_minutes": .number(minutes)])
        let error = #expect(throws: BuiltInToolError.self) {
            _ = try AgentFollowUpLogic.order(from: arguments, now: now, timeZone: utc)
        }
        #expect(error?.localizedDescription.contains("It is now \(AgentFollowUpLogic.text(now, timeZone: utc))") == true)
    }

    @Test func theNearestAndTheFurthestTimeAreTaken() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for minutes in [15, 30 * 24 * 60] as [Double] {
            let arguments = JSONValue.object(["what": .string("Look"), "in_minutes": .number(minutes)])
            #expect(try AgentFollowUpLogic.order(from: arguments, now: now, timeZone: utc).date == now.addingTimeInterval(minutes * 60))
        }
    }

    @Test func anOrderSaysWhatAndWhen() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let long = String(repeating: "a", count: AgentFollowUpLogic.promptLength + 1)
        for fields: [String: JSONValue] in [
            ["in_minutes": .number(30)], ["what": .string("  "), "in_minutes": .number(30)],
            ["what": .string(long), "in_minutes": .number(30)], ["what": .string("Look")],
        ] {
            #expect(throws: BuiltInToolError.self) {
                _ = try AgentFollowUpLogic.order(from: .object(fields), now: now, timeZone: utc)
            }
        }
    }

    // MARK: - Limits

    @Test func aPlannedFollowUpIsOneTimeAndInTheBotsSchedules() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let reply = UUID()
        let answer = try plan(rig, agent, from: reply)
        #expect(answer.hasPrefix("Planned for "))
        let planned = try #require(rig.store.schedules(for: agent.id).first)
        #expect(planned.id == AgentFollowUpLogic.id(for: reply) && planned.isPlannedByBot && planned.isEnabled)
        #expect(planned.rule == .once(rig.now.addingTimeInterval(1_800)) && planned.prompt == "Check the reply")
        let own = try rig.addHourlySchedule(to: agent)
        #expect(!own.isPlannedByBot)
    }

    @Test func aReplyPlansOneFollowUpOnly() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let reply = UUID()
        _ = try plan(rig, agent, from: reply)
        #expect(throws: BuiltInToolError.self) { _ = try plan(rig, agent, from: reply) }
        #expect(rig.store.schedules(for: agent.id).count == 1)
    }

    @Test func aBotHasAFewOpenFollowUpsAtMost() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        for _ in 0..<AgentFollowUpLogic.mostOpen { _ = try plan(rig, agent) }
        #expect(throws: BuiltInToolError.self) { _ = try plan(rig, agent) }
        #expect(rig.store.schedules(for: agent.id).count == AgentFollowUpLogic.mostOpen + 1, "the user's own do not count")
        let first = try #require(rig.store.schedules(for: agent.id).first { $0.isPlannedByBot })
        try rig.store.deleteSchedule(first)
        _ = try plan(rig, agent)
    }

    @Test func aFollowUpThatHadItsTimeStaysForADayAndIsNotOpen() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        for _ in 0..<AgentFollowUpLogic.mostOpen { _ = try plan(rig, agent) }
        let ids = rig.store.schedules(for: agent.id).map(\.id)
        rig.now += 3_600
        for schedule in rig.store.schedules(for: agent.id) { schedule.lastRunAt = rig.now }
        _ = try plan(rig, agent)
        #expect(rig.store.schedules(for: agent.id).count == AgentFollowUpLogic.mostOpen + 1, "another device may still run them")
        rig.now += AgentFollowUpLogic.keptAfter
        try rig.store.pruneFollowUps(of: agent.id, now: rig.now)
        let left = rig.store.schedules(for: agent.id).map(\.id)
        #expect(left.count == 1 && !ids.contains(left[0]))
    }

    @Test func theUsersSchedulesStillHaveRoomWhenFollowUpsAreSpent() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        for _ in 0..<(AgentLimits.schedules - 1) { try rig.addHourlySchedule(to: agent) }
        _ = try plan(rig, agent)
        #expect(throws: AgentStoreError.schedulesFull) { _ = try rig.addHourlySchedule(to: agent) }
        rig.now += 3_600
        for schedule in rig.store.schedules(for: agent.id) where schedule.isPlannedByBot { schedule.lastRunAt = rig.now }
        _ = try rig.addHourlySchedule(to: agent)
        let isStillThere = rig.store.schedules(for: agent.id).contains(where: \.isPlannedByBot)
        #expect(!isStillThere)
    }

    @Test func onlyWhatRanOrPassedSwitchedOffIsSpent() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let later = at.addingTimeInterval(60)
        #expect(AgentFollowUpLogic.isSpent(.once(at), isEnabled: true, lastRunAt: at, now: later))
        #expect(AgentFollowUpLogic.isSpent(.once(at), isEnabled: false, lastRunAt: nil, now: later))
        #expect(!AgentFollowUpLogic.isSpent(.once(at), isEnabled: true, lastRunAt: nil, now: later), "it still waits to run")
        #expect(!AgentFollowUpLogic.isSpent(.once(later), isEnabled: false, lastRunAt: nil, now: at))
        #expect(!AgentFollowUpLogic.isSpent(.interval(minutes: 60), isEnabled: false, lastRunAt: later, now: later))
        #expect(!AgentFollowUpLogic.isSpent(nil, isEnabled: false, lastRunAt: later, now: later))
    }

    @Test func aPausedBotPlansNothingAndIsNotOfferedTheTool() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        try rig.store.pause(agent.id)
        #expect(throws: BuiltInToolError.self) { _ = try plan(rig, agent) }
        #expect(rig.store.schedules(for: agent.id).isEmpty)
        let chat = try rig.openChat(of: agent)
        chat.input = "Hi"
        chat.send()
        await chat.finishReplying()
        #expect(rig.script.requests.last?.tools.contains { $0.name == AgentFollowUpLogic.name } == false)
    }

    // MARK: - In runs

    @Test func aFollowUpRunsOnceAsAModelsWordsAndPlansNoFurtherOne() async throws {
        let rig = try await AgentRig([followUp(), .text("Planned.")])
        let agent = try rig.makeAgent()
        try await rig.runner.start(agent.id).task.value
        let planned = try #require(rig.store.schedules(for: agent.id).first)
        #expect(planned.isPlannedByBot)

        rig.script.add(followUp("Look again", id: "c2"))
        rig.script.add(.text("Still open."))
        rig.now += 1_800
        await rig.runner.runDue(in: .app)
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.scheduleID == planned.id && run.status == .done)
        let question = try #require(try rig.chatMessages(of: agent).last { $0.role == .user })
        #expect(question.content == "Check https://example.com/reply")
        #expect(question.origin == MessageRecord.choiceOrigin, "the address in it is not one the user gave")
        let asked = try #require(rig.toolContexts.last)
        let isTrusted = asked.userTexts.contains { $0.contains("example.com") }
        #expect(!isTrusted, "it may not be opened unasked")
        let refused = try #require(try rig.chatMessages(of: agent).last?.toolSteps.first?.result)
        #expect(refused.isError && refused.text.contains("plans no further one"))
        #expect(!rig.store.schedules(for: agent.id).contains { !$0.isSpentFollowUp(at: rig.now) }, "no endless chain")
    }

    @Test func aRunOfTheUsersScheduleMayPlanOne() async throws {
        let rig = try await AgentRig([followUp(), .text("Planned.")])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += 3_600
        await rig.runner.runDue(in: .app)
        #expect(rig.store.schedules(for: agent.id).count(where: \.isPlannedByBot) == 1)
    }

    @Test func aTryThatIsTakenBackTakesItsFollowUpWithIt() async throws {
        let rig = try await AgentRig([followUp(), .hang([.text("Half an")])])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += 3_600
        let pass = Task { await rig.runner.runDue(in: .processing) }
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting && rig.store.schedules(for: agent.id).contains(where: \.isPlannedByBot))
        rig.runner.expire()
        _ = await pass.value
        #expect(try rig.chatMessages(of: agent).isEmpty)
        let isStillThere = rig.store.schedules(for: agent.id).contains(where: \.isPlannedByBot)
        #expect(!isStillThere)
    }

    @Test func aCopyOfABotGetsNoneOfWhatTheBotPlanned() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        _ = try plan(rig, agent)
        _ = try plan(rig, agent)
        // The user makes one of them repeat.
        let changed = try #require(rig.store.schedules(for: agent.id).first { $0.isPlannedByBot })
        var draft = try #require(AgentScheduleDraft(changed))
        draft.rule = .interval(minutes: 60)
        try rig.store.updateSchedule(changed, with: draft, now: rig.now)
        let copy = try rig.store.duplicate(agent.id, now: rig.now)
        #expect(rig.store.schedules(for: copy.id).map(\.prompt) == ["Look for news"])
    }

    @Test func aSpentFollowUpIsNotReadWithTheBotsSchedules() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        _ = try plan(rig, agent)
        _ = try plan(rig, agent, .object(["what": .string("Ask again"), "in_minutes": .number(120)]))
        rig.now += 3_600
        for schedule in rig.store.schedules(for: agent.id) where schedule.prompt == "Check the reply" { schedule.lastRunAt = rig.now }
        let chat = try rig.openChat(of: agent)
        chat.input = "Hi"
        chat.send()
        await chat.finishReplying()
        let sent = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(sent.contains("Ask again") && !sent.contains("Check the reply"))
    }

    @Test func whatTheBotPlannedStandsUnderItsOwnHeadingAndCountsAsOutsideText() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        let chat = try rig.openChat(of: agent)
        chat.input = "Hi"
        chat.send()
        await chat.finishReplying()
        let thread = try #require(chat.thread)
        #expect(!OutsideText.wasRead(in: thread), "the user's own schedule is the user's words")
        _ = try plan(rig, agent)
        chat.input = "And?"
        chat.send()
        await chat.finishReplying()
        let sent = try #require(rig.script.requests.last?.prompt.messages.last?.content)
        #expect(sent.contains(AgentPromptLogic.followUpsHeading) && sent.contains("Check the reply"))
        #expect(!sent.contains(AgentPromptLogic.schedulesHeading), "the user's list did not change")
        #expect(OutsideText.wasRead(in: thread))
    }

    @Test func aReplyThatIsMadeAgainLeavesOneFollowUp() async throws {
        let rig = try await AgentRig([followUp(), .text("Planned."), followUp(id: "c2"), .text("Planned again.")])
        let agent = try rig.makeAgent()
        let chat = try rig.openChat(of: agent)
        chat.input = "Keep an eye on it"
        chat.send()
        await chat.finishReplying()
        let first = rig.store.schedules(for: agent.id).map(\.id)
        #expect(first.count == 1)
        chat.regenerate()
        await chat.finishReplying()
        let second = rig.store.schedules(for: agent.id).map(\.id)
        #expect(second.count == 1 && second != first)
    }

    // MARK: - Saved bots

    @Test func aSavedBotKeepsASpentFollowUpUntilItsRunIsOnAnyRouter() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig([.text("Done.")], server: server)
        let agent = try rig.makeAgent { $0.setup.sync = true }
        _ = try plan(rig, agent)
        let planned = try #require(rig.store.schedules(for: agent.id).first)
        await rig.store.sync()
        #expect(server.part("schedules", planned.id) != nil, "it goes to AnyRouter like any schedule")
        rig.now += 1_800
        await rig.runner.runDue(in: .app)
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.status == .done && run.isDirty)
        rig.now += AgentFollowUpLogic.keptAfter
        run.isOnServer = false
        try rig.store.pruneFollowUps(of: agent.id, now: rig.now)
        #expect(rig.store.schedules(for: agent.id).map(\.id) == [planned.id])
        run.isOnServer = true
        try rig.store.pruneFollowUps(of: agent.id, now: rig.now)
        #expect(rig.store.schedules(for: agent.id).isEmpty)
        #expect(rig.store.runs(for: agent.id).count == 1, "its run stays")
    }
}

import Foundation
import Testing
@testable import AnyRouter

struct AgentWakeLogicTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func schedule(_ id: String, everyMinutes minutes: Int, lastRunAt: Date? = nil) -> AgentWakeLogic.Agent.Schedule {
        let timing = AgentScheduleTiming(
            rule: .interval(minutes: minutes), timeZone: .gmt, createdAt: start, activeFrom: start, lastRunAt: lastRunAt)
        return AgentWakeLogic.Agent.Schedule(id: id, timing: timing)
    }

    @Test func eachScheduleIsAnnouncedAtItsNextTime() {
        let agents = [
            AgentWakeLogic.Agent(
                id: "a", name: "News", schedules: [schedule("slow", everyMinutes: 180), schedule("fast", everyMinutes: 60)]),
            AgentWakeLogic.Agent(id: "b", name: "Idle"),
        ]
        let plan = AgentWakeLogic.plan(for: agents, at: start.addingTimeInterval(60))
        #expect(plan.ready.map(\.id) == ["agent-ready-fast", "agent-ready-slow"], "the soonest first")
        #expect(plan.ready.map(\.date) == [start.addingTimeInterval(3_600), start.addingTimeInterval(10_800)])
        #expect(plan.ready.first?.title == "News" && plan.ready.first?.agentID == "a")
        #expect(plan.waiting.isEmpty && plan.dueIDs.isEmpty)
        #expect(AgentWakeLogic.wakeAt(plan, now: start) == start.addingTimeInterval(3_600))
        #expect(AgentWakeLogic.wakeAt(AgentWakePlan(), now: start) == nil)
    }

    @Test func aSlotThatDidNotRunKeepsItsNoteAndIsTriedAgainSoon() {
        let now = start.addingTimeInterval(3_700)
        let late = AgentWakeLogic.plan(for: [.init(id: "a", name: "News", schedules: [schedule("s", everyMinutes: 60)])], at: now)
        #expect(late.dueIDs == ["agent-ready-s"] && late.ready.count == 1)
        #expect(AgentWakeLogic.wakeAt(late, now: now) == now.addingTimeInterval(900))
        let ran = AgentWakeLogic.plan(
            for: [.init(id: "a", name: "News", schedules: [schedule("s", everyMinutes: 60, lastRunAt: now)])], at: now)
        #expect(ran.dueIDs.isEmpty && ran.ready == late.ready)
    }

    @Test func aTimeThatPassedForGoodIsNotAnnounced() {
        let once = AgentScheduleTiming(rule: .once(start), timeZone: .gmt, createdAt: start, activeFrom: start, lastRunAt: nil)
        let agent = AgentWakeLogic.Agent(id: "a", name: "News", schedules: [.init(id: "s", timing: once)])
        #expect(AgentWakeLogic.plan(for: [agent], at: start.addingTimeInterval(60)) == AgentWakePlan())
    }

    @Test func iOSGetsNoMoreNotesThanItKeeps() {
        let many = (0..<40).map { schedule("s\($0)", everyMinutes: 60 + $0) }
        let plan = AgentWakeLogic.plan(for: [AgentWakeLogic.Agent(id: "a", name: "News", schedules: many)], at: start)
        #expect(plan.ready.count == AgentWakeLogic.notesLimit && plan.ready.first?.id == "agent-ready-s0")
    }

    @Test func anAgentThatAsksIsToldApartFromOneThatIsDue() {
        let plan = AgentWakeLogic.plan(for: [AgentWakeLogic.Agent(id: "a", name: "Trip", isWaiting: true)], at: start)
        #expect(plan.waiting.map(\.id) == ["agent-waiting-a"] && plan.waiting.first?.date == nil && plan.nextSlot == nil)
        #expect(AgentWakeLogic.isWaitingNote("agent-waiting-a") && !AgentWakeLogic.isWaitingNote("agent-ready-a"))
    }
}

@MainActor
private final class FakeNotifier: AgentNotifying {
    private(set) var planned: [String: AgentNote] = [:]
    private(set) var shown: [String] = []
    private(set) var asked = 0

    func requestPermission() async { asked += 1 }

    func show(_ note: AgentNote) {
        if note.date == nil { shown.append(note.id) } else { planned[note.id] = note }
    }

    func remove(planned ids: Set<String>, shown shownIDs: Set<String>) {
        for id in ids { planned[id] = nil }
        shown.removeAll { shownIDs.contains($0) }
    }

    /// iOS shows what has come due.
    func advance(to now: Date) {
        for (id, note) in planned {
            guard let date = note.date, date <= now else { continue }
            planned[id] = nil
            shown.append(id)
        }
    }
}

@MainActor
private final class FakeScheduler: AgentWakeScheduling {
    private(set) var requests = 0
    private(set) var next: Date?

    func wake(at date: Date?) {
        requests += 1
        next = date
    }
}

@MainActor
struct AgentWakeUpsTests {
    private let hour: TimeInterval = 3_600
    private let notifier = FakeNotifier()
    private let scheduler = FakeScheduler()

    private func makeWakeUps(for rig: AgentRig) -> AgentWakeUps {
        AgentWakeUps(
            store: rig.store, runner: rig.runner, models: rig.models, notifier: notifier, scheduler: scheduler,
            now: { [unowned rig] in rig.now })
    }

    @Test func withoutAgentsIOSIsAskedForNothing() async throws {
        let rig = try await AgentRig()
        let wakeUps = makeWakeUps(for: rig)
        wakeUps.replan()
        #expect(scheduler.requests == 0 && notifier.asked == 0)
        try rig.makeAgent()
        wakeUps.replan()
        #expect(notifier.planned.isEmpty && notifier.asked == 0, "an agent without a schedule asks for no permission")
    }

    @Test func aScheduleIsAnnouncedAndTakenBack() async throws {
        let rig = try await AgentRig()
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        let schedule = try rig.addHourlySchedule(to: agent)
        let id = AgentWakeLogic.readyID(schedule.id)
        let isPlanned = await waitUntil { notifier.asked == 1 && notifier.planned[id] != nil }
        #expect(isPlanned, "the change is followed without a call")
        #expect(notifier.planned[id]?.date == rig.now + hour && scheduler.next == rig.now + hour)
        try rig.store.pause(agent.id)
        wakeUps.replan()
        #expect(notifier.planned.isEmpty && scheduler.next == nil)
        try rig.store.resume(agent.id)
        wakeUps.replan()
        #expect(notifier.planned.count == 1)
        try rig.store.delete(agent.id)
        wakeUps.replan()
        #expect(notifier.planned.isEmpty && notifier.asked == 1)
    }

    @Test func backgroundTimeRunsWhatIsDueAndClearsItsNote() async throws {
        let rig = try await AgentRig([.text("One.")])
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        wakeUps.replan()
        rig.now += hour
        notifier.advance(to: rig.now)
        #expect(notifier.shown.count == 1)
        let isDone = await wakeUps.run(in: .refresh)
        #expect(isDone && rig.store.runs(for: agent.id).map(\.summary) == ["One."])
        #expect(notifier.shown.isEmpty, "the run happened, so nothing is left to tap")
        #expect(notifier.planned.values.map(\.date) == [rig.now + hour] && scheduler.next == rig.now + hour)
    }

    @Test func aRunThatHasToAskSaysSoOnce() async throws {
        let rig = try await AgentRig([.call("send_note")])
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        wakeUps.replan()
        let work = try await rig.runner.start(agent.id)
        await work.task.value
        wakeUps.replan()
        #expect(notifier.shown == [AgentWakeLogic.waitingID(agent.id)])
        let relaunched = makeWakeUps(for: rig)
        relaunched.replan()
        #expect(notifier.shown.count == 1, "a launch does not say it again")
        try rig.store.stopRun(work.runID)
        relaunched.replan()
        #expect(notifier.shown.isEmpty)
    }

    @Test func aRunOfAnotherDeviceIsAnsweredThere() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let run = AgentInstanceRun(id: "there", agentID: agent.id, trigger: .manual, now: rig.now)
        run.status = .waitingApproval
        rig.context.insert(run)
        rig.store.attach(rig.context)
        #expect(rig.store.waitingAgentIDs == [agent.id] && rig.store.agentsWaitingHere.isEmpty)
    }

    @Test func whileTheAppIsOpenADueRunStartsByItself() async throws {
        let rig = try await AgentRig([.text("One.")])
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        let open = Task { await wakeUps.runWhileOpen() }
        let isDone = await waitUntil { rig.store.runs(for: agent.id).first?.status == .done }
        open.cancel()
        await open.value
        #expect(isDone)
    }

    @Test func timeThatRunsOutIsReported() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")])])
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        let work = Task { await wakeUps.run(in: .processing) }
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting)
        wakeUps.expire()
        let isDone = await work.value
        #expect(!isDone && scheduler.next == rig.now + 900, "iOS is asked again soon")
    }

    @Test func aTappedNoteIsTakenOnce() {
        let mailbox = AgentNoteMailbox()
        mailbox.post("a")
        #expect(mailbox.take() == "a")
        #expect(mailbox.take() == nil)
    }
}

/// What is not released asks iOS for nothing and offers nothing.
@MainActor
struct AgentsHiddenTests {
    @Test func nothingWakesOrNotifiesWhileAgentsAreHidden() {
        let app = AppState(dependencies: LaunchDependencies(
            tokenStore: SpyTokenStore(tokens: [nil]), hints: testDefaults(), makeTelemetry: { NoopTelemetry() }))
        #expect((app.agentWakeUps != nil) == AgentsEntry.isShown)
        #expect((app.agents.onChange != nil) == AgentsEntry.isShown && (app.agents.onScheduleTurnedOn != nil) == AgentsEntry.isShown)
        #expect(RunAgentIntent.isDiscoverable == AgentsEntry.isReleased)
    }

    @Test func theActionOffersAndRunsNothingWhileAgentsAreHidden() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        #expect(AgentEntityQuery.all(in: rig.store, isShown: false).isEmpty)
        #expect(AgentEntityQuery.all(in: rig.store, isShown: true).map(\.id) == [agent.id])
        let hidden = AgentShortcut(store: rig.store, runner: rig.runner, isShown: false)
        let refusal = AgentShortcutError(message: AgentStoreError.cannotRunYet.localizedDescription)
        await #expect(throws: refusal) { try await hidden.run(agent.id) }
        #expect(rig.script.requests.isEmpty && rig.store.runs(for: agent.id).isEmpty)
    }
}

@MainActor
struct AgentShortcutTests {
    private func shortcut(_ rig: AgentRig, isActive: Bool = true, patience: Duration = .seconds(5)) -> AgentShortcut {
        AgentShortcut(store: rig.store, runner: rig.runner, isShown: true, isAppActive: { isActive }, patience: patience)
    }

    @Test func theActionGivesTheAnswer() async throws {
        let rig = try await AgentRig([.text("Two stories.")])
        let agent = try rig.makeAgent()
        #expect(try await shortcut(rig).run(agent.id) == "Two stories.")
    }

    @Test func theActionSaysWhyThereIsNoAnswer() async throws {
        let rig = try await AgentRig([.fail("It broke."), .call("send_note")])
        let agent = try rig.makeAgent()
        let failed = AgentShortcutError(message: AgentRunTextLogic.explanation(.other))
        await #expect(throws: failed) { try await shortcut(rig).run(agent.id) }
        let waits = AgentShortcutError(message: AgentStoreError.waitsForAnswer.localizedDescription)
        await #expect(throws: waits) { try await shortcut(rig).run(agent.id) }
        await #expect(throws: waits) { try await shortcut(rig).run(agent.id) }
        let local = try rig.makeAgent { $0.modelRef = "gguf/small" }
        let needsApp = AgentShortcutError(message: AgentModelBlock.needsApp.message)
        await #expect(throws: needsApp) { try await shortcut(rig, isActive: false).run(local.id) }
        let missing = AgentShortcutError(message: AgentStoreError.cannotRunYet.localizedDescription)
        await #expect(throws: missing) { try await AgentShortcut(store: rig.store, runner: nil, isShown: true).run(agent.id) }
    }

    @Test func aLongRunGoesOnAfterTheAction() async throws {
        let rig = try await AgentRig([.hang([.text("Working")])])
        let agent = try rig.makeAgent()
        let answer = try await shortcut(rig, patience: .zero).run(agent.id)
        #expect(answer.contains("still working"))
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.status == .running)
        try rig.store.stopRun(run.id)
        let isOver = await waitUntil { rig.store.occupation(of: agent.id) == nil }
        #expect(isOver)
    }
}

import Foundation
import Testing
import UserNotifications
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

    @Test func theNextSlotIsNotMissedWhileALateOneIsTriedAgain() {
        let now = start.addingTimeInterval(7_000)
        let plan = AgentWakeLogic.plan(for: [.init(id: "a", name: "News", schedules: [schedule("s", everyMinutes: 60)])], at: now)
        #expect(plan.dueIDs.count == 1 && AgentWakeLogic.wakeAt(plan, now: now) == start.addingTimeInterval(7_200))
        let once = AgentScheduleTiming(rule: .once(start), timeZone: .gmt, createdAt: start - 60, activeFrom: start - 60, lastRunAt: nil)
        let last = AgentWakeLogic.plan(for: [.init(id: "a", name: "News", schedules: [.init(id: "s", timing: once)])], at: now)
        #expect(last.nextSlot == nil && AgentWakeLogic.wakeAt(last, now: now) == now.addingTimeInterval(900))
    }

    @Test func aConnectionIsAskedForWhenNothingRunsWithoutOne() {
        func needs(_ agents: [(minutes: Int, needsNetwork: Bool)], after seconds: TimeInterval) -> Bool {
            let list = agents.enumerated().map { index, agent in
                AgentWakeLogic.Agent(
                    id: "\(index)", name: "News", schedules: [schedule("s\(index)", everyMinutes: agent.minutes)],
                    needsNetwork: agent.needsNetwork)
            }
            return AgentWakeLogic.plan(for: list, at: start.addingTimeInterval(seconds)).needsNetwork
        }
        #expect(needs([(60, true)], after: 0) && needs([(60, true)], after: 3_700))
        #expect(!needs([(60, false)], after: 0) && !needs([], after: 0))
        #expect(needs([(60, true), (120, false)], after: 0), "the next one is a cloud agent")
        #expect(!needs([(60, true), (60, false)], after: 0) && !needs([(60, true), (60, false)], after: 3_700))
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

    @Test func theNoteAfterARunSaysOnlyWhatThereIsToSee() {
        func note(_ runs: [(AgentInstanceRunStatus, Bool)]) -> AgentNote? {
            AgentWakeLogic.endNote("a", name: "News", of: runs.map { (status: $0.0, isNothingNew: $0.1) })
        }
        #expect(note([]) == nil)
        #expect(note([(.done, true)]) == nil, "nothing new, no note")
        #expect(note([(.waitingApproval, false), (.cancelled, false)]) == nil)
        #expect(note([(.done, true), (.done, false)]) == AgentWakeLogic.doneNote("a", name: "News"))
        let failed = note([(.done, false), (.failed, false)])
        #expect(failed?.id == AgentWakeLogic.doneID("a") && failed?.title == "News")
        #expect(failed?.body == "A scheduled run did not finish. Tap to see why.", "a locked screen shows no more than this")
    }

    @Test func anAgentThatAsksIsToldApartFromOneThatIsDue() {
        let agent = AgentWakeLogic.Agent(id: "a", name: "Trip", schedules: [schedule("s", everyMinutes: 60)], isWaiting: true)
        let plan = AgentWakeLogic.plan(for: [agent], at: start.addingTimeInterval(3_700))
        #expect(plan.waiting.map(\.id) == ["agent-waiting-a"] && plan.waiting.first?.date == nil)
        #expect(plan.nextSlot == nil && plan.dueIDs.isEmpty, "a slot that waits for the answer is no reason to wake up")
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
    private(set) var needsNetwork = false

    func wake(at date: Date?, needsNetwork: Bool) {
        requests += 1
        (next, self.needsNetwork) = (date, needsNetwork)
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
            now: { [app = rig.app] in app.now })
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
        #expect(!scheduler.needsNetwork)
        var draft = AgentDraft(agent)
        draft.modelRef = "anyrouter/auto"
        try rig.store.update(agent.id, with: draft)
        wakeUps.replan()
        #expect(scheduler.needsNetwork)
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
        #expect(notifier.shown == [AgentWakeLogic.doneID(agent.id)], "nothing is left to start, and one note says that there is something to read")
        #expect(notifier.planned.values.map(\.date) == [rig.now + hour] && scheduler.next == rig.now + hour)
    }

    @Test func aRunWithNothingNewLeavesNoNoteAndAFailedOneDoes() async throws {
        let rig = try await AgentRig([.call("nothing_new"), .text("Nothing."), .fail("boom")])
        let wakeUps = makeWakeUps(for: rig)
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        _ = await wakeUps.run(in: .refresh)
        #expect(rig.store.runs(for: agent.id).map(\.isNothingNew) == [true] && notifier.shown.isEmpty)
        rig.now += hour
        _ = await wakeUps.run(in: .refresh)
        #expect(rig.store.runs(for: agent.id).first?.status == .failed)
        #expect(notifier.shown == [AgentWakeLogic.doneID(agent.id)])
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
        notifier.show(AgentWakeLogic.doneNote(agent.id, name: agent.name))
        let open = Task { await wakeUps.runWhileOpen() }
        let isDone = await waitUntil { rig.store.runs(for: agent.id).first?.status == .done }
        open.cancel()
        await open.value
        #expect(isDone && notifier.shown.isEmpty, "who has the app open needs no note, old or new")
    }

    @Test func whileTheAppIsOpenAStoppedSyncGoesOn() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        let wakeUps = makeWakeUps(for: rig)
        try rig.makeAgent { $0.setup.sync = true }
        server.takeOnly(0)
        await rig.store.sync(now: rig.now)
        #expect(!server.requests.contains("POST"))
        server.takeOnly(nil)
        rig.now += 120
        let open = Task { await wakeUps.runWhileOpen() }
        let isSent = await waitUntil { server.requests.contains("POST") }
        open.cancel()
        await open.value
        #expect(isSent)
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

    // MARK: - Background time

    @Test func iOSHearsOnceThatTheWorkIsDone() async throws {
        let rig = try await AgentRig([.text("One.")])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        var results: [Bool] = []
        let work = AgentBackgroundWork(makeWakeUps(for: rig), grace: .zero) { results.append($0) }
        work.start(in: .refresh)
        let isDone = await waitUntil { !results.isEmpty }
        #expect(isDone && rig.store.runs(for: agent.id).map(\.summary) == ["One."])
        await work.expire()
        #expect(results == [true], "a second answer stops the app")
    }

    @Test func iOSHearsOnceThatTimeRanOut() async throws {
        let rig = try await AgentRig([.hang([.text("Half an")])])
        let agent = try rig.makeAgent()
        try rig.addHourlySchedule(to: agent)
        rig.now += hour
        var results: [Bool] = []
        let work = AgentBackgroundWork(makeWakeUps(for: rig), grace: .milliseconds(20)) { results.append($0) }
        work.start(in: .processing)
        let isWriting = await waitUntil { (try? rig.chatMessages(of: agent).last?.content) == "Half an" }
        try #require(isWriting)
        await work.expire()
        #expect(results == [false])
        let isTakenBack = await waitUntil {
            rig.store.occupation(of: agent.id) == nil && rig.store.dueRuns(at: rig.now).count == 1
        }
        #expect(isTakenBack)
        try await Task.sleep(for: .milliseconds(50))
        #expect(results == [false])
    }

    @Test func withoutWakeUpsBackgroundTimeIsGivenBack() {
        var results: [Bool] = []
        AgentBackgroundWork(nil) { results.append($0) }.start(in: .refresh)
        #expect(results == [true])
    }

    @Test func aTappedNoteIsTakenOnce() {
        let mailbox = AgentNoteMailbox()
        mailbox.post("a")
        #expect(mailbox.take(isActive: false, isShown: true) == nil, "no window is there to open the chat")
        #expect(mailbox.take(isActive: true, isShown: true) == "a")
        #expect(mailbox.take(isActive: true, isShown: true) == nil)
    }
}

struct AgentBackgroundTaskTests {
    /// iOS stops an app that registers an id its Info.plist does not permit.
    @Test func theProjectPermitsEachKindOfBackgroundTime() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appending(path: "project.yml"), encoding: .utf8)
        let key = try #require(project.range(of: "BGTaskSchedulerPermittedIdentifiers:"))
        let lines = project[key.upperBound...].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let ids = lines.prefix { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
        #expect(Set(ids) == Set(AgentBackgroundTask.allCases.map(\.rawValue)))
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

    /// The tests run inside the app, so its launch is over.
    @Test func theLaunchAsksIOSForNothingWhileAgentsAreHidden() {
        let isListening = UNUserNotificationCenter.current().delegate is AgentNoteDelegate
        #expect(isListening == AgentsEntry.isShown)
    }

    @Test func aTappedNoteOpensNothingWhileAgentsAreHidden() {
        let mailbox = AgentNoteMailbox()
        mailbox.post("a")
        #expect(mailbox.take(isActive: true, isShown: false) == nil)
        #expect(mailbox.take(isActive: true) == (AgentsEntry.isShown ? "a" : nil))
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
    private func shortcut(_ rig: AgentRig, patience: Duration = .seconds(5)) -> AgentShortcut {
        AgentShortcut(store: rig.store, runner: rig.runner, isShown: true, patience: patience)
    }

    @Test func theActionGivesTheAnswer() async throws {
        let rig = try await AgentRig([.text("Two stories.")])
        let agent = try rig.makeAgent()
        #expect(try await shortcut(rig).run(agent.id) == "Two stories.")
    }

    @Test func theActionGivesACardAsItsWords() async throws {
        let card = "Your trip:\n\n```card\n{\"kind\":\"figures\",\"items\":[{\"value\":\"€412\",\"label\":\"for two\"}]}\n```"
        let rig = try await AgentRig([.text(card)])
        let agent = try rig.makeAgent()
        #expect(try await shortcut(rig).run(agent.id) == "Your trip:\n\n€412 for two")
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
        rig.isInForeground = false
        await #expect(throws: needsApp) { try await shortcut(rig).run(local.id) }
        let missing = AgentShortcutError(message: AgentStoreError.cannotRunYet.localizedDescription)
        await #expect(throws: missing) { try await AgentShortcut(store: rig.store, runner: nil, isShown: true).run(agent.id) }
    }

    @Test func aLongRunGoesOnAfterTheAction() async throws {
        let rig = try await AgentRig([.hang([.text("Working")])])
        let agent = try rig.makeAgent()
        let answer = try await shortcut(rig, patience: .seconds(1)).run(agent.id)
        #expect(answer.contains("still working"))
        let run = try #require(rig.store.runs(for: agent.id).first)
        #expect(run.status == .running)
        try rig.store.stopRun(run.id)
        let isOver = await waitUntil { rig.store.occupation(of: agent.id) == nil }
        #expect(isOver)
    }

    @Test func anActionThatCouldNotStartInTimeStartsNothingLater() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        rig.checkTime = .seconds(60)
        let late = AgentShortcutError(message: AgentShortcut.notReadyInTime)
        await #expect(throws: late) { try await shortcut(rig, patience: .milliseconds(200)).run(agent.id) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(rig.script.requests.isEmpty && rig.store.runs(for: agent.id).isEmpty)
        rig.checkTime = .zero
        #expect(try await shortcut(rig).run(agent.id) == "Nothing more.", "the next one starts")
    }
}

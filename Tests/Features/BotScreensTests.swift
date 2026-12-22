import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// What the Bots screens do with the user's bots, on a store that sends nothing.
@MainActor
struct BotScreensTests {
    private let context: ModelContext
    private let store: AgentStore
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        store = AgentStore(context: context)
    }

    private func makeBot(_ name: String, icon: String? = nil) throws -> AgentInstanceRecord {
        var draft = store.newBotDraft()
        draft.name = name
        if let icon { draft.icon = icon }
        return try store.create(draft, now: now)
    }

    // MARK: - Faces

    @Test func eachNewBotStartsWithAFaceOfItsOwn() throws {
        let bots = try ["One", "Two", "Three"].map { try makeBot($0) }
        #expect(Set(bots.map { store.avatar(of: $0).body }).count == 3)
        #expect(store.faces(besides: bots[0].id).map(\.name).sorted() == ["Three", "Two"], "a bot is not compared with itself")
    }

    /// A face with a shape from a newer version survives an edit of the name.
    @Test func editingABotKeepsAFaceThisVersionCannotDraw() throws {
        let bot = try makeBot("One", icon: "a2.octopus.teal.wide")
        var draft = AgentDraft(bot)
        draft.name = "Uno"
        try store.update(bot.id, with: draft, now: now)
        #expect(bot.icon == "a2.octopus.teal.wide" && store.avatar(of: bot).color == .teal)
    }

    // MARK: - Making one

    /// iOS asks about notifications when a schedule turns on, and that question must not come up over the form.
    @Test func aNewBotsScheduleWaitsUntilTheFormIsGone() throws {
        var questions = 0
        store.onScheduleTurnedOn = { questions += 1 }
        var draft = store.newBotDraft()
        draft.name = "News"
        let bot = try store.create(draft, running: .daily(hour: 8, minute: 0), now: now)
        let schedules = store.schedules(for: bot.id)
        #expect(schedules.map(\.isEnabled) == [false] && questions == 0)
        #expect(schedules.first?.title == "News")

        try store.turnOnSchedules(of: bot.id, now: now)
        #expect(store.schedules(for: bot.id).map(\.isEnabled) == [true] && questions == 1)
        try store.turnOnSchedules(of: bot.id, now: now)
        #expect(questions == 1, "it is asked once")
    }

    @Test func aTimeThatCannotBeLeavesNoHalfMadeBot() throws {
        var draft = store.newBotDraft()
        draft.name = "News"
        #expect(throws: AgentStoreError.scheduleInvalid) { try store.create(draft, running: .once(now), now: now) }
        #expect(store.agents.isEmpty)
        #expect(try store.schedules(for: store.create(draft, running: nil, now: now).id).isEmpty)
    }

    /// What the original learned and did is its own, and two bots on one clock would cost twice unasked.
    @Test func aCopyHasTheSetupButNoHistoryAndDoesNotRun() throws {
        let bot = try makeBot("News", icon: BotAvatar(.block, .violet, .round, mark: "newspaper").code)
        var draft = AgentDraft(bot)
        (draft.setup.goal, draft.setup.maxRunsPerDay) = ("Tell me the news", 3)
        try store.update(bot.id, with: draft, now: now)
        try store.addMemory("Skip sports", for: bot.id, now: now)
        var schedule = AgentScheduleDraft()
        schedule.prompt = "Look"
        try store.addSchedule(schedule, for: bot.id, now: now)
        // It was valid when it was made, and a copy of it could never run.
        schedule.rule = .once(now.addingTimeInterval(60))
        try store.addSchedule(schedule, for: bot.id, now: now)
        context.insert(AgentInstanceRun(agentID: bot.id, trigger: .manual, now: now))

        let copy = try store.duplicate(bot.id, now: now.addingTimeInterval(120))
        #expect(copy.name == "News 2" && copy.setup.goal == "Tell me the news" && copy.setup.maxRunsPerDay == 3)
        #expect(store.memory(for: copy.id).isEmpty && store.runs(for: copy.id).isEmpty)
        #expect(store.schedules(for: copy.id).map(\.isEnabled) == [false], "the time that passed is not copied")
        let face = store.avatar(of: copy)
        #expect(face.body != .block && face.color == .violet && face.mark == "newspaper", "told apart by its shape")
    }

    // MARK: - Now

    @Test func aRowSaysWhatTheBotWaitsFor() throws {
        let bot = try makeBot("Trip")
        let run = AgentInstanceRun(agentID: bot.id, trigger: .manual, now: now)
        run.status = .waitingApproval
        run.summary = "Wants to set an alarm"
        // Through the store, so it counts the bots that wait.
        try store.change { $0.insert(run) }
        let row = store.row(for: bot, now: now)
        #expect(row.status == .waiting && row.line == "Needs your OK: Wants to set an alarm" && row.date == now)
        #expect(store.waitingCount == 1)

        // On this device the question is the call itself.
        let step = ToolStep(call: ToolCall(id: "c1", name: "web_search", argumentsJSON: "{}"))
        let reply = try makeReply(to: bot, steps: [step])
        run.messageID = reply.id
        let question = try #require(store.question(of: run))
        #expect(question == ToolRowLogic.title(for: step) && question != run.summary)
    }

    @Test func onlyTheBotThatWritesLooksBusy() throws {
        let bot = try makeBot("Trip"), other = try makeBot("News")
        let reply = try makeReply(to: bot, steps: [])
        #expect(store.liveMood(of: bot.id) == nil, "an old reply is not live")
        LiveReplies.shared.begin(reply.id)
        defer { LiveReplies.shared.end(reply.id) }
        #expect(store.liveMood(of: bot.id) == .thinking)
        #expect(store.liveMood(of: other.id) == nil)
        #expect(store.isReplying(bot.id) && !store.isReplying(other.id))
    }

    private func makeReply(to bot: AgentInstanceRecord, steps: [ToolStep]) throws -> MessageRecord {
        let threadID = try store.openThread(for: bot.id, now: now)
        let thread = try #require(try context.fetch(FetchDescriptor<ThreadRecord>()).first { $0.id == threadID })
        let reply = MessageRecord(role: .assistant, content: "")
        context.insert(reply)
        reply.thread = thread
        reply.toolSteps = steps
        try context.save()
        return reply
    }
}

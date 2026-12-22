import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentSyncerTests {
    private let server = AgentServerDouble()
    private let context: ModelContext

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func makeSyncer(
        tokens: FakeTokens = FakeTokens("sk-ar-test"), account: String = "user_a", server other: AgentServerDouble? = nil
    ) -> AgentSyncer {
        let server = other ?? self.server
        let api = server.makeAPI()
        return AgentSyncer(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { server.session() }),
            tokens: tokens, context: context, account: account)
    }

    /// An agent made on this device and saved to the signed-in account, before its first sync.
    private func insertNew(_ id: String, name: String) {
        let agent = AgentInstanceRecord(id: id, name: name, isDirty: true)
        agent.accountID = "user_a"
        context.insert(agent)
    }

    private func records() throws -> [AgentInstanceRecord] { try context.fetch(FetchDescriptor<AgentInstanceRecord>()) }

    private func record(_ id: String) throws -> AgentInstanceRecord? {
        try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first { $0.id == id }
    }

    @Test func aSyncReadsTheWholeAgentAndASecondOneReadsOnlyTheList() async throws {
        server.put("a", config: ["goal": .string("Watch the news")])
        let syncer = makeSyncer()
        try await syncer.run()
        #expect(try records().map(\.id) == ["a"])
        #expect(try record("a")?.config == ["goal": .string("Watch the news")])
        try await syncer.run()
        #expect(server.requests == ["GET", "GET a", "GET"])
    }

    /// The bug this layer had: the list has no `config`, a pull wrote the missing field over the agent's, and the next
    /// edit sent the blank to the server.
    @Test func aSyncAndThenAnEditKeepTheConfigOnBothSides() async throws {
        server.put("a", config: ["goal": .string("Watch the news")])
        let syncer = makeSyncer()
        try await syncer.run()
        try await syncer.run()
        let agent = try #require(try record("a"))
        agent.name = "Renamed"
        agent.updatedAt = Date()
        agent.isDirty = true
        try await syncer.run()
        #expect(server.name(of: "a") == "Renamed" && server.config(of: "a") == ["goal": .string("Watch the news")])
        #expect(!agent.isDirty && agent.config == ["goal": .string("Watch the news")])
    }

    @Test func editsOnTwoDevicesMerge() async throws {
        server.put("a", config: ["goal": .string("old"), "maxRunsPerDay": .number(24)])
        let syncer = makeSyncer()
        try await syncer.run()
        let agent = try #require(try record("a"))
        agent.config["goal"] = .string("new")
        agent.isDirty = true
        server.put("a", name: "Renamed elsewhere", config: ["goal": .string("old"), "maxRunsPerDay": .number(5)])
        try await syncer.run()
        #expect(server.name(of: "a") == "Renamed elsewhere")
        #expect(server.config(of: "a") == ["goal": .string("new"), "maxRunsPerDay": .number(5)])
        #expect(agent.name == "Renamed elsewhere" && !agent.isDirty)
    }

    @Test func anAgentWhoseNewerCopyCannotBeReadIsNotPushed() async throws {
        server.put("a", config: ["goal": .string("old")])
        server.put("b")
        let syncer = makeSyncer()
        try await syncer.run()
        for agent in try context.fetch(FetchDescriptor<AgentInstanceRecord>()) {
            agent.name = "Edited"
            agent.isDirty = true
        }
        server.put("a", config: ["goal": .string("theirs")])
        server.refuse("GET a", status: 500)
        await #expect(throws: AnyRouterError.http(status: 500, message: "Refused 500")) { try await syncer.run() }
        #expect(server.config(of: "a") == ["goal": .string("theirs")] && !server.requests.contains("PATCH a"))
        #expect(try record("a")?.isDirty == true)
        #expect(server.name(of: "b") == "Edited", "one refused agent does not hold the others back")
        server.refuse("GET a", status: nil)
        try await syncer.run()
        #expect(server.name(of: "a") == "Edited")
        #expect(server.config(of: "a") == ["goal": .string("theirs")])
    }

    @Test func anAgentMissingFromTheListIsRemovedOnlyWhenTheServerSaysItIsGone() async throws {
        server.put("moved")
        server.put("gone")
        let syncer = makeSyncer()
        try await syncer.run()
        server.leaveOutOfTheList("moved")
        server.remove("gone")
        try await syncer.run()
        #expect(try records().map(\.id) == ["moved"])
    }

    /// Without its bot the reply would go on as a plain chat, with the tools and files of the chats.
    @Test func anAgentDeletedElsewhereStopsWriting() async throws {
        server.put("a")
        let syncer = makeSyncer()
        try await syncer.run()
        let thread = ThreadRecord(title: "Bot")
        thread.agentID = "a"
        context.insert(thread)
        let live = MessageRecord(role: .assistant, content: "")
        let waiting = MessageRecord(role: .assistant, content: "")
        for reply in [live, waiting] {
            context.insert(reply)
            reply.thread = thread
        }
        let saved = AgentRunRecord(threadID: thread.id, messageID: waiting.id, modelID: "apple/foundation")
        saved.enter(.awaitingApproval, at: .approve)
        context.insert(saved)
        let stopped = Counter()
        LiveReplies.shared.begin(live.id) { _ = stopped.next() }
        defer { LiveReplies.shared.end(live.id) }
        server.remove("a")
        try await syncer.run()
        #expect(try records().isEmpty && thread.agentID == nil)
        #expect(stopped.next() == 2, "stopped once")
        #expect(try context.fetchCount(FetchDescriptor<AgentRunRecord>()) == 0, "no card is left")
    }

    @Test func one404DoesNotRemoveAnAgentThatTheListHas() async throws {
        let syncer = makeSyncer()
        _ = try await syncedAgent(syncer)
        server.put("a", name: "Newer", config: ["goal": .string("g")])
        server.refuse("GET a", status: 404)
        try await syncer.run()
        #expect(try records().map(\.name) == ["Bot"])
        #expect(try AgentParts.memory(of: "a", in: context).map(\.text) == ["Likes tea"])
        server.refuse("GET a", status: nil)
        try await syncer.run()
        #expect(try records().map(\.name) == ["Newer"])
    }

    /// Deleted on another device, while this one holds something that AnyRouter never got.
    @Test(arguments: ["memory", "schedules", "runs"])
    func anAgentWithAnUnsentPartOutlivesADelete(_ kind: String) async throws {
        let syncer = makeSyncer()
        _ = try await syncedAgent(syncer)
        let item = try #require(try AgentParts.memory(of: "a", in: context).first)
        let schedule = try #require(try AgentParts.schedules(of: "a", in: context).first)
        let run = try #require(try AgentParts.runs(of: "a", in: context).first)
        switch kind {
        case "memory": item.isDirty = true
        case "schedules": schedule.baseUpdatedAt = nil
        default: run.isDirty = true
        }
        server.remove("a")
        try await syncer.run()
        #expect(try records().map(\.id) == ["a"] && server.config(of: "a") == ["goal": .string("g")])
        #expect(server.part("memory", item.id) != nil && server.part("schedules", schedule.id) != nil)
        #expect(server.part("runs", run.id) != nil && !item.isDirty && !schedule.isDirty && !run.isDirty)
    }

    @Test func aListThatNeverEndsRemovesNothing() async throws {
        server.put("a")
        let syncer = makeSyncer()
        try await syncer.run()
        server.remove("a")
        server.neverFinishTheList()
        try await syncer.run()
        #expect(try records().map(\.id) == ["a"])
        #expect(server.requests.suffix(AgentInstancesClient.maxPages).allSatisfy { $0 == "GET" })
    }

    @Test func aNewAgentIsCreatedAndADeletedOneGoesAway() async throws {
        server.put("old")
        let syncer = makeSyncer()
        try await syncer.run()
        insertNew("new", name: "New")
        try record("old")?.deletedAt = Date()
        try await syncer.run()
        #expect(server.name(of: "new") == "New" && server.name(of: "old") == nil)
        #expect(try records().map(\.id) == ["new"])
        #expect(try record("new")?.isDirty == false)
        #expect(try record("old") == nil)
    }

    @Test func aRetriedCreateSendsTheEditsMadeSince() async throws {
        server.put("a", name: "First try")
        server.leaveOutOfTheList("a")
        insertNew("a", name: "Edited since")
        try await makeSyncer().run()
        #expect(server.requests == ["GET", "POST", "PATCH a"])
        #expect(server.name(of: "a") == "Edited since")
        #expect(try record("a")?.isDirty == false)
    }

    @Test func anEditOutlivesADeleteOnAnotherDevice() async throws {
        server.put("a", config: ["goal": .string("g")])
        let syncer = makeSyncer()
        try await syncer.run()
        let agent = try #require(try record("a"))
        agent.name = "Still wanted"
        agent.isDirty = true
        server.remove("a")
        try await syncer.run()
        try await syncer.run()
        #expect(server.name(of: "a") == "Still wanted" && server.config(of: "a") == ["goal": .string("g")])
    }

    @Test func aChangeMadeAfterADeleteBringsTheAgentBack() async throws {
        server.put("a")
        let syncer = makeSyncer()
        try await syncer.run()
        try record("a")?.deletedAt = AgentInstanceClock.date(fromMillis: 2_500)
        server.put("a", name: "Changed later")
        try await syncer.run()
        #expect(try records().map(\.name) == ["Changed later"])
        // Deleted here after everything the server has, and already gone there: the 404 counts as done.
        try record("a")?.deletedAt = Date()
        server.refuse("DELETE a", status: 404)
        try await syncer.run()
        #expect(try record("a") == nil)
    }

    @Test func signedOutAndSessionErrorsAreThrownWithoutARequest() async throws {
        await #expect(throws: AnyRouterError.signedOut) { try await makeSyncer(tokens: FakeTokens(nil)).run() }
        let api = server.makeAPI()
        let noSession = AgentSyncer(
            client: AgentInstancesClient(
                config: api.config, session: api.session, sessionToken: { throw ClerkSignInFailure.message("ended") }),
            tokens: FakeTokens("sk-ar-test"), context: context, account: "user_a")
        await #expect(throws: AgentInstancesClient.SessionNeeded()) { try await noSession.run() }
        #expect(server.requests.isEmpty)
    }

    /// Reads agent "a" from the server, then gives it a memory item, a run and a schedule that the server has too.
    private func syncedAgent(_ syncer: AgentSyncer) async throws -> AgentInstanceRecord {
        server.put("a", config: ["goal": .string("g")])
        try await syncer.run()
        let item = AgentMemoryItem(agentID: "a", scope: .agent, kind: "fact", text: "Likes tea", source: .user)
        (item.baseUpdatedAt, item.isDirty) = (1_000, false)
        let run = AgentInstanceRun(agentID: "a", trigger: .manual)
        (run.isOnServer, run.isDirty) = (true, false)
        let schedule = AgentScheduleRecord(
            agentID: "a", title: "", prompt: "Look", rule: .daily(hour: 8, minute: 0), timeZoneID: "UTC")
        (schedule.baseUpdatedAt, schedule.isDirty) = (1_000, false)
        context.insert(item)
        context.insert(run)
        context.insert(schedule)
        return try #require(try record("a"))
    }

    // MARK: - Versions

    @Test func twoDevicesThatPatchFromTheSameCopyBothKeepTheirChange() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        agent.icon = "bolt"
        agent.isDirty = true
        // The other device writes after this one has read the list.
        server.beforeNext("PATCH a") { $0.put("a", name: "Renamed elsewhere", config: ["goal": .string("g")]) }
        try await syncer.run()
        #expect(Array(server.requests.suffix(3)) == ["PATCH a", "GET a", "PATCH a"])
        #expect(server.name(of: "a") == "Renamed elsewhere" && agent.name == "Renamed elsewhere")
        #expect(agent.icon == "bolt" && !agent.isDirty)
    }

    @Test func anOlderServerLeavesTheEditWaiting() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        server.beOld()
        agent.name = "Edited"
        agent.isDirty = true
        await #expect(throws: AnyRouterError.http(status: 400, message: "Refused 400")) { try await syncer.run() }
        #expect(server.requests.filter { $0 == "PATCH a" }.count == 1, "asked once, not again and again")
        #expect(agent.isDirty && agent.name == "Edited" && server.name(of: "a") == "Bot")
        server.beOld(false)
        try await syncer.run()
        #expect(!agent.isDirty && server.name(of: "a") == "Edited")
    }

    @Test func tooManyRequestsStopsTheSync() async throws {
        server.put("a")
        server.put("b")
        server.refuse("GET a", status: 429)
        server.refuse("GET b", status: 429)
        await #expect(throws: AgentRateLimited(retryAfter: nil)) { try await makeSyncer().run() }
        #expect(server.requests.count == 2)
    }

    /// The same body is refused each time, so it is sent once for each edit. Nothing else waits for it.
    @Test func anAgentThatIsTooLargeWaitsForAnEdit() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        insertNew("b", name: "Other")
        (agent.name, agent.isDirty, agent.updatedAt) = ("Huge", true, Date())
        server.refuse("PATCH a", status: 413, code: "request_too_large")
        try await syncer.run()
        try await syncer.run()
        #expect(server.requests.filter { $0 == "PATCH a" }.count == 1 && server.name(of: "b") == "Other")
        #expect(agent.isTooLarge && agent.isDirty && agent.name == "Huge")
        server.refuse("PATCH a", status: nil)
        (agent.name, agent.updatedAt) = ("Small", Date().addingTimeInterval(1))
        #expect(!agent.isTooLarge)
        try await syncer.run()
        #expect(server.name(of: "a") == "Small" && !agent.isDirty && agent.tooLargeEdit == nil)
    }

    /// The agent was deleted and made again elsewhere, so AnyRouter has its new document and none of its parts.
    @Test func anAgentMadeAgainElsewhereGetsItsPartsBack() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        let item = try #require(try AgentParts.memory(of: "a", in: context).first)
        server.remove("a")
        server.put("a", name: "Made again")
        try await syncer.run()
        #expect(agent.name == "Made again" && item.text == "Likes tea" && !item.isDirty)
        #expect(server.part("memory", item.id)?["text"] == .string("Likes tea"))
        #expect(try AgentParts.schedules(of: "a", in: context).map(\.prompt) == ["Look"])
    }

    private func insertEnded(_ id: String, at date: Date, isSent: Bool = false) {
        let run = AgentInstanceRun(id: id, agentID: "a", trigger: .manual, now: date)
        (run.status, run.endedAt, run.isOnServer, run.isDirty) = (.done, date, isSent, !isSent)
        context.insert(run)
    }

    /// AnyRouter counts each run it gets as one of today, so the old ones would stop the next slots of the agent for days.
    @Test(arguments: [false, true])
    func aCopyThatWasMadeAgainGetsOnlyTheRunsThatEndedSince(_ hadHeardOfTheDelete: Bool) async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        // The server's clock stands near 1970.
        let before = Date(timeIntervalSince1970: 1)
        for index in 0..<30 { insertEnded("old\(index)", at: before, isSent: true) }
        insertEnded("offline", at: before)
        insertEnded("since", at: Date())
        server.remove("a")
        if hadHeardOfTheDelete { try AgentParts.forgetServer(of: agent, in: context) }
        server.put("a", name: "Made again")
        try await syncer.run()
        #expect(server.part("runs", "since")?["status"] == .string("done") && server.part("runs", "offline") == nil)
        #expect(server.partRequests.filter { $0 == "POST a/runs" }.count == 2, "with the one that is still going")
        let runs = try AgentParts.runs(of: "a", in: context)
        #expect(runs.count == 33 && runs.allSatisfy { !$0.isDirty })
    }

    /// AnyRouter made the copy an hour ago, and this device did not hear of it.
    @Test func aCreateWhoseAnswerGotLostSendsOnlyTheRunsThatEndedSince() async throws {
        let hourAgo = Date().addingTimeInterval(-3_600)
        let server = AgentServerDouble(clock: AgentInstanceClock.millis(from: hourAgo))
        let syncer = makeSyncer(server: server)
        insertNew("a", name: "Bot")
        insertEnded("before", at: hourAgo.addingTimeInterval(-3_600))
        server.beforeNext("POST") { $0.put("a") }
        server.refuse("POST", status: 500)
        await #expect(throws: AnyRouterError.http(status: 500, message: "Refused 500")) { try await syncer.run() }
        #expect(try record("a")?.base == nil && server.name(of: "a") == "Bot")

        insertEnded("inBetween", at: hourAgo.addingTimeInterval(-60))
        insertEnded("since", at: Date())
        server.refuse("POST", status: nil)
        try await syncer.run()
        #expect(server.requests.filter { $0 == "POST" }.count == 1, "the list has it, so it is not made twice")
        #expect(server.part("runs", "since")?["status"] == .string("done"))
        #expect(server.partRequests.filter { $0 == "POST a/runs" }.count == 1)
        let runs = try AgentParts.runs(of: "a", in: context)
        #expect(runs.count == 3 && runs.allSatisfy { !$0.isDirty })
        #expect(try record("a")?.base != nil)
    }

    @Test func aCopyThatThisDeviceMakesAgainStartsWithoutTheOldRuns() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        for run in try AgentParts.runs(of: "a", in: context) { run.status = .done }
        insertEnded("offline", at: Date())
        (agent.setup.sync, agent.isCopyDeletionPending) = (false, true)
        try await syncer.run()
        #expect(server.name(of: "a") == nil && agent.accountID == nil)
        (agent.setup.sync, agent.accountID) = (true, "user_a")
        try await syncer.run()
        #expect(server.name(of: "a") != nil && !server.partRequests.contains("POST a/runs"))
        let runs = try AgentParts.runs(of: "a", in: context)
        #expect(runs.count == 2 && runs.allSatisfy { !$0.isDirty })
    }

    @Test func aDocumentThatSaysOffDoesNotTurnSavingOffHere() async throws {
        server.put("a", config: ["sync": .bool(false)])
        let syncer = makeSyncer()
        try await syncer.run()
        let agent = try #require(try record("a"))
        #expect(agent.setup.sync && !agent.isDirty && agent.accountID == "user_a")
        server.put("a", name: "Renamed", config: ["sync": .bool(false)])
        try await syncer.run()
        #expect(agent.setup.sync && agent.name == "Renamed")
    }

    // MARK: - Accounts

    /// A signs out and B signs in. What A saved, edited, made and deleted stays on the device, and none of it reaches B.
    @Test func anotherAccountLeavesTheAgentsAlone() async throws {
        server.put("clean")
        server.put("edited")
        server.put("deleted")
        try await makeSyncer().run()
        let edited = try #require(try record("edited"))
        edited.name = "Edited by A"
        edited.isDirty = true
        try record("deleted")?.deletedAt = Date()
        insertNew("new", name: "Made by A")

        server.signIn("user_b")
        server.put("b")
        let before = server.requests.count
        try await makeSyncer(account: "user_b").run()
        #expect(Array(server.requests.dropFirst(before)) == ["GET", "GET b"])
        #expect(Set(try records().map(\.id)) == ["clean", "edited", "deleted", "new", "b"])
        #expect(try record("b")?.accountID == "user_b" && edited.accountID == "user_a" && edited.isDirty)
        #expect(server.name(of: "new") == nil && server.name(of: "deleted") == "Bot" && server.name(of: "edited") == "Bot")

        server.signIn("user_a")
        try await makeSyncer().run()
        #expect(server.name(of: "new") == "Made by A" && server.name(of: "edited") == "Edited by A")
        #expect(server.name(of: "deleted") == nil)
        #expect(try record("deleted") == nil)
        #expect(try record("b") != nil, "and B's agent stays while A is signed in")
    }

    @Test func aSyncStopsWhenAnotherAccountSignsInMeanwhile() async throws {
        server.put("a")
        try await makeSyncer().run()
        let agent = try #require(try record("a"))
        agent.name = "Edited by A"
        agent.isDirty = true
        let syncer = makeSyncer()
        server.beforeNext("GET") { $0.signIn("user_b") }
        await #expect(throws: AgentInstancesClient.AccountChanged()) { try await syncer.run() }
        #expect(agent.isDirty && server.name(of: "a") == "Bot" && !server.requests.contains("PATCH a"))
    }

    @Test func anAgentOfThisDeviceIsNeverOverwrittenByOneWithItsId() async throws {
        let local = AgentInstanceRecord(id: "a", name: "Mine", isDirty: true)
        context.insert(local)
        server.put("a", name: "Theirs")
        try await makeSyncer().run()
        #expect(server.requests == ["GET"] && local.name == "Mine")
        #expect(try records().count == 1)
    }

    // MARK: - Save to AnyRouter

    @Test func aKeptCopyIsNeverReadBackAndNothingIsSent() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        agent.setup.sync = false
        agent.name = "Only here"
        agent.isDirty = true
        server.put("a", name: "Changed there")
        let before = server.requests.count
        try await syncer.run()
        #expect(Array(server.requests.dropFirst(before)) == ["GET"])
        #expect(try records().map(\.name) == ["Only here"] && server.name(of: "a") == "Changed there")
        // Gone from the server, by whatever way: the agent on this device stays.
        server.remove("a")
        try await syncer.run()
        #expect(try records().map(\.name) == ["Only here"])
    }

    @Test func savingAgainMergesWithTheKeptCopy() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        agent.setup.sync = false
        agent.name = "Only here"
        agent.isDirty = true
        try await syncer.run()
        agent.setup.sync = true
        try await syncer.run()
        #expect(server.name(of: "a") == "Only here" && server.config(of: "a")?["goal"] == .string("g"))
        #expect(try records().count == 1 && !agent.isDirty)
    }

    @Test func deletingTheCopyLeavesTheAgentWholeOnTheDevice() async throws {
        let syncer = makeSyncer()
        let agent = try await syncedAgent(syncer)
        let forgotten = AgentMemoryItem(agentID: "a", scope: .agent, kind: "fact", text: "", source: .user)
        forgotten.deletedAt = Date()
        let dropped = AgentScheduleRecord(
            agentID: "a", title: "", prompt: "Old", rule: .daily(hour: 9, minute: 0), timeZoneID: "UTC")
        dropped.deletedAt = Date()
        context.insert(forgotten)
        context.insert(dropped)
        agent.setup.sync = false
        agent.isCopyDeletionPending = true
        server.refuse("DELETE a", status: 500)
        await #expect(throws: AnyRouterError.self) { try await syncer.run() }
        #expect(agent.isCopyDeletionPending && server.name(of: "a") != nil, "it waits for the next sync")
        server.refuse("DELETE a", status: nil)
        try await syncer.run()
        #expect(server.name(of: "a") == nil && !agent.isCopyDeletionPending && agent.base == nil)
        #expect(agent.setup.goal == "g")
        let item = try #require(try AgentParts.memory(of: "a", in: context).first)
        #expect(item.text == "Likes tea" && item.baseUpdatedAt == nil && item.isDirty)
        let run = try #require(try AgentParts.runs(of: "a", in: context).first)
        #expect(!run.isOnServer && run.isDirty && agent.accountID == nil)
        #expect(try AgentParts.schedules(of: "a", in: context).map(\.prompt) == ["Look"])
        try await syncer.run()
        #expect(server.name(of: "a") == nil, "an agent that is not saved is not created again")
    }

    @Test func anAgentDeletedOnAnotherDeviceTakesItsPartsWithIt() async throws {
        let syncer = makeSyncer()
        _ = try await syncedAgent(syncer)
        let shared = AgentMemoryItem(agentID: "a", scope: .user, kind: "fact", text: "Lives in Hue", source: .user)
        let chat = ThreadRecord(title: "Bot")
        chat.agentID = "a"
        context.insert(shared)
        context.insert(chat)
        server.remove("a")
        try await syncer.run()
        #expect(try records().isEmpty)
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).map(\.text) == ["Lives in Hue"])
        #expect(try context.fetchCount(FetchDescriptor<AgentInstanceRun>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<AgentScheduleRecord>()) == 0)
        #expect(shared.agentID == nil && chat.agentID == nil)
    }
}

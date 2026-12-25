import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentStoreTests {
    private let server = AgentServerDouble()
    private let context: ModelContext
    private let store: AgentStore
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let api = server.makeAPI()
        store = AgentStore(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { [server] in server.session() }),
            tokens: FakeTokens("sk-ar-test"), context: context)
        store.isSignedIn = { true }
    }

    private func draft(_ name: String = "Bot", sync: Bool = true) -> AgentDraft {
        var draft = AgentDraft(sync: sync)
        draft.name = name
        return draft
    }

    private func schedule(_ rule: AgentScheduleRule = .interval(minutes: 60)) -> AgentScheduleDraft {
        var draft = AgentScheduleDraft()
        draft.prompt = " Look for news "
        draft.rule = rule
        draft.timeZoneID = "UTC"
        return draft
    }

    /// An agent that AnyRouter has.
    private func savedAgent() async throws -> AgentInstanceRecord {
        let agent = try store.create(draft(), now: now)
        await store.sync()
        try #require(agent.base != nil && !agent.isDirty)
        return agent
    }

    // MARK: - Agents

    @Test func withoutADataStoreNothingIsShownOrPretended() async throws {
        let empty = AgentStore()
        #expect(empty.agents.isEmpty && empty.memory(for: "a").isEmpty && empty.nextDue(for: "a") == nil)
        #expect(empty.syncState == .signedOut && !empty.newDraft().setup.sync)
        #expect(throws: AgentStoreError.notReady) { try empty.create(draft(sync: false)) }
        empty.accountChanged(signedIn: false)
        #expect(throws: AgentStoreError.notReady) { try empty.pause("a") }
        await empty.sync()
        empty.attach(context)
        #expect(throws: AgentStoreError.notFound) { try empty.pause("a") }
        #expect(throws: AgentStoreError.signInFirst) { try empty.create(draft()) }
        try empty.create(draft(sync: false))
        #expect(store.agents.count == 1)
    }

    @Test func aNewAgentStartsOnApplesModelAndIsKeptOnTheDevice() throws {
        var form = store.newDraft()
        #expect(form.setup.sync && form.modelRef == "apple/foundation", "signed in, so it is saved unless the user says no")
        form.name = "  Morning news "
        form.summary = " "
        form.icon = "newspaper"
        form.setup.goal = "Sum up the news"
        let agent = try store.create(form, now: now)
        #expect(agent.name == "Morning news" && agent.detailDescription == nil && agent.setup.goal == "Sum up the news")
        #expect(agent.isDirty && agent.status == .active && store.agent(agent.id) === agent)
        #expect(store.badges == [agent.id: AgentBadge(name: "Morning news", icon: "newspaper")])
        let second = try store.create(draft("Second"), now: now.addingTimeInterval(1))
        #expect(store.agents.map(\.id) == [second.id, agent.id])
    }

    @Test func aDraftThatTheServerWouldRefuseIsRefusedHere() {
        #expect(throws: AgentStoreError.nameMissing) { try store.create(draft("  ")) }
        #expect(throws: AgentStoreError.tooLong(limit: 120)) { try store.create(draft(String(repeating: "a", count: 121))) }
        var long = draft()
        long.summary = String(repeating: "a", count: 2_001)
        #expect(throws: AgentStoreError.tooLong(limit: 2_000)) { try store.create(long) }
        long.summary = ""
        long.setup.instructions = String(repeating: "a", count: AgentLimits.setupBytes)
        #expect(throws: AgentStoreError.setupTooLong) { try store.create(long) }
        #expect(throws: AgentStoreError.tooLong(limit: 120)) { try store.create(draft(String(repeating: "👩‍🚀", count: 40))) }
        #expect(store.agents.isEmpty)
    }

    @Test func anEditIsMarkedAndItsChatFollowsANewModel() async throws {
        let agent = try await savedAgent()
        let chat = try store.openThread(for: agent.id, now: now)
        var form = AgentDraft(agent)
        #expect(agent.accountID == "user_a" && form.name == "Bot" && form.summary.isEmpty && form.modelRef == "apple/foundation")
        form.name = "Renamed"
        form.summary = "What it does"
        form.setup.sync = false
        try store.update(agent.id, with: form, now: now)
        #expect(agent.name == "Renamed" && agent.detailDescription == "What it does" && agent.isDirty && agent.updatedAt == now)
        #expect(agent.setup.sync, "only the switch itself stops the saving, because it asks about the copy")
        form.modelRef = "anyrouter/auto"
        try store.update(agent.id, with: form, now: now)
        let thread = try #require(try context.fetch(FetchDescriptor<ThreadRecord>()).first { $0.id == chat })
        #expect(thread.modelID == "anyrouter/auto")
        #expect(throws: AgentStoreError.nameMissing) { try store.update(agent.id, with: AgentDraft()) }
    }

    @Test func pausingStopsTheScheduleAndResumingStartsIt() throws {
        let agent = try store.create(draft(), now: now)
        try store.addSchedule(schedule(), for: agent.id, now: now)
        try store.addSchedule(schedule(.once(now.addingTimeInterval(600))), for: agent.id, now: now)
        #expect(store.nextDue(for: agent.id, at: now) == now.addingTimeInterval(600))
        try store.pause(agent.id, now: now)
        #expect(agent.status == .paused && store.nextDue(for: agent.id, at: now) == nil)
        try store.resume(agent.id, now: now)
        #expect(agent.status == .active && store.nextDue(for: agent.id, at: now) != nil)
    }

    @Test func aDeletedAgentLeavesAtOnceAndItsChatStays() async throws {
        let agent = try await savedAgent()
        let id = agent.id
        try store.addMemory("Likes tea", for: id)
        _ = try store.openThread(for: id)
        try store.delete(id, now: now)
        #expect(store.agents.isEmpty && store.badges.isEmpty && store.memory(for: id).isEmpty)
        #expect(try context.fetch(FetchDescriptor<ThreadRecord>()).map(\.agentID) == [nil])
        #expect(server.name(of: id) != nil && agent.deletedAt == now, "the server hears of it at the next sync")
        await store.sync()
        #expect(server.name(of: id) == nil)
        #expect(try context.fetchCount(FetchDescriptor<AgentInstanceRecord>()) == 0)

        let local = try store.create(draft(sync: false))
        try store.delete(local.id)
        #expect(try context.fetchCount(FetchDescriptor<AgentInstanceRecord>()) == 0, "it was never anywhere else")
    }

    // MARK: - Save to AnyRouter

    @Test func stoppingWithTheCopyKeptSendsNothingMore() async throws {
        let agent = try await savedAgent()
        #expect(store.hasServerCopy(agent.id) && !store.hasUnsentChanges(agent.id))
        try store.addMemory("Likes tea", for: agent.id)
        #expect(store.hasUnsentChanges(agent.id), "memory waits for its own sync")
        try store.stopSaving(agent.id, deletingCopy: false, now: now)
        try store.pause(agent.id)
        #expect(!store.hasUnsentChanges(agent.id) && store.memory(for: agent.id).allSatisfy(\.isLocalOnly))
        await store.sync()
        #expect(server.name(of: agent.id) == "Bot" && !server.requests.contains("PATCH \(agent.id)"))
        #expect(store.agents.count == 1 && agent.status == .paused)
        let ran = AgentInstanceRun(agentID: agent.id, trigger: .manual)
        ran.status = .done
        try store.change { $0.insert(ran) }
        try store.startSaving(agent.id)
        #expect(!ran.isDirty, "it would count as a run of today")
        #expect(agent.setup.sync && store.hasUnsentChanges(agent.id) && !store.memory(for: agent.id).contains(where: \.isLocalOnly))
    }

    @Test func sharedMemoryThatWasNotSentStaysHereToo() async throws {
        let agent = try await savedAgent()
        let item = try store.addMemory("Lives in Hue", scope: .user, for: agent.id)
        try store.stopSaving(agent.id, deletingCopy: false)
        #expect(item.isLocalOnly && item.accountID == "user_a")
        await store.sync()
        #expect(server.part("memory", item.id) == nil && store.memory(for: agent.id).map(\.text) == ["Lives in Hue"])
    }

    @Test func stoppingWithTheCopyDeletedKeepsTheAgentHere() async throws {
        let agent = try await savedAgent()
        try store.stopSaving(agent.id, deletingCopy: true)
        #expect(agent.isCopyDeletionPending && store.hasUnsentChanges(agent.id))
        await store.sync()
        #expect(server.name(of: agent.id) == nil && store.agent(agent.id) != nil)
        #expect(!store.hasServerCopy(agent.id) && !store.hasUnsentChanges(agent.id))

        let local = try store.create(draft(sync: false))
        try store.stopSaving(local.id, deletingCopy: true)
        #expect(!local.isCopyDeletionPending, "there is no copy to delete")
        #expect(!store.hasUnsentChanges("nobody") && !store.hasServerCopy("nobody"))
    }

    @Test func theSyncSaysHowItWent() async throws {
        #expect(store.syncState == .idle(last: nil))
        try store.create(draft())
        server.refuse("POST", status: 500)
        await store.sync()
        #expect(store.syncState == .failed("Refused 500") && store.agents.count == 1)
        server.refuse("POST", status: 401)
        await store.sync()
        #expect(store.syncState == .needsSignIn, "its fix is a sign-in, not a second try")
        server.refuse("POST", status: nil)
        await store.sync()
        guard case .idle(let last) = store.syncState else { Issue.record("\(store.syncState)"); return }
        #expect(last != nil)
        store.isSignedIn = { false }
        let sent = server.requests.count
        await store.sync()
        #expect(store.syncState == .signedOut && server.requests.count == sent)
    }

    @Test func theFixTriesAgainFirstAndAsksForASignInOnlyWhenThatIsWhatIsMissing() async throws {
        let agent = try store.create(draft())
        var signIns = 0
        try await store.repairSync { signIns += 1 }
        #expect(signIns == 0 && !agent.isDirty, "a second try was enough")

        try store.pause(agent.id)
        server.refuse("GET", status: 401)
        try await store.repairSync { signIns += 1 }
        #expect(signIns == 1 && store.syncState == .needsSignIn, "the user closed the sheet, so the note is still there")
        #expect(store.agents.map(\.id) == [agent.id] && store.hasUnsentChanges(agent.id), "and the bot is as it was")
        try await store.repairSync { server.refuse("GET", status: nil) }
        #expect(store.syncState != .needsSignIn && !store.hasUnsentChanges(agent.id))
    }

    @Test func anAutomaticSyncWaitsAndLongerAfterARefusal() async throws {
        await store.syncIfDue(now: now)
        await store.syncIfDue(now: now.addingTimeInterval(299))
        #expect(server.requests == ["GET"])
        let agent = try store.create(draft())
        await store.syncIfDue(now: now.addingTimeInterval(300))
        #expect(store.syncState == .idle(last: now.addingTimeInterval(300)) && !agent.isDirty)
        server.beOld()
        try store.pause(agent.id)
        await store.syncIfDue(now: now.addingTimeInterval(600))
        guard case .failed(let words) = store.syncState else { Issue.record("\(store.syncState)"); return }
        #expect(words.contains("stay on this device") && store.hasUnsentChanges(agent.id))
        let sent = server.requests.count
        await store.syncIfDue(now: now.addingTimeInterval(2_399))
        #expect(server.requests.count == sent)
        await store.syncIfDue(now: now.addingTimeInterval(2_400))
        #expect(server.requests.count > sent)
    }

    /// A first sync may have more to send than AnyRouter takes in a minute. It goes on where it stopped, and sends nothing twice.
    @Test func aSyncThatMadeTooManyChangesGoesOnLater() async throws {
        let agent = try await savedAgent()
        for index in 0..<5 { try store.addMemory("Fact \(index)", for: agent.id) }
        server.takeOnly(2)
        await store.continueSync(now: now)
        #expect(store.hasUnsentChanges(agent.id), "nothing was stopped, so nothing goes on")
        await store.sync(now: now)
        guard case .failed(let words) = store.syncState else { Issue.record("\(store.syncState)"); return }
        #expect(words.contains("later") && store.hasUnsentChanges(agent.id))
        server.takeOnly(nil)
        let sent = server.partRequests.count
        for wait in [0.0, 59] {
            await store.sync(now: now.addingTimeInterval(wait))
            await store.syncIfDue(now: now.addingTimeInterval(wait))
            await store.continueSync(now: now.addingTimeInterval(wait))
        }
        #expect(server.partRequests.count == sent, "a server that asked for time is left alone")
        await store.continueSync(now: now.addingTimeInterval(120))
        let writes = server.partRequests.filter { $0.hasPrefix("PUT") }
        #expect(writes.count == 5 && Set(writes).count == 5)
        #expect(!store.hasUnsentChanges(agent.id) && store.syncState == .idle(last: now.addingTimeInterval(120)))
        let all = server.requests.count
        await store.continueSync(now: now.addingTimeInterval(600))
        #expect(server.requests.count == all, "it is done")
    }

    /// The limit counts for a user, so the next account does not wait for it.
    @Test func anotherAccountDoesNotWaitForTheLimitOfTheLast() async throws {
        try store.create(draft(), now: now)
        server.takeOnly(0)
        await store.sync()
        server.takeOnly(nil)
        signOut()
        try await signIn("user_b")
        #expect(store.syncState != .signedOut)
    }

    @Test func whatIsTooLargeIsNotCalledUnsentButNotSaved() async throws {
        let agent = try await savedAgent()
        let item = try store.addMemory("Long", for: agent.id)
        #expect(!store.isTooLargeToSave(agent.id) && !store.isTooLargeToSave("nobody"))
        server.refuse("PUT \(agent.id)/memory/\(item.id)", status: 413, code: "request_too_large")
        await store.sync()
        guard case .idle(.some) = store.syncState else { Issue.record("\(store.syncState)"); return }
        #expect(store.isTooLargeToSave(agent.id) && !store.hasUnsentChanges(agent.id))
        server.refuse("PUT \(agent.id)/memory/\(item.id)", status: nil)
        try store.editMemory(item, text: "Short")
        #expect(!store.isTooLargeToSave(agent.id) && store.hasUnsentChanges(agent.id))
        await store.sync()
        #expect(server.part("memory", item.id)?["text"] == .string("Short") && !store.hasUnsentChanges(agent.id))
    }

    // MARK: - Accounts

    /// The sync that a sign-in starts runs in a task of its own.
    private func signIn(_ account: String) async throws {
        server.signIn(account)
        store.isSignedIn = { true }
        store.accountChanged(signedIn: true)
        try await waitUntil { if case .idle(.some) = store.syncState { true } else { false } }
    }

    private func signOut() {
        store.isSignedIn = { false }
        store.accountChanged(signedIn: false)
    }

    private func waitUntil(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(isDone())
    }

    @Test func theNextAccountSeesTheAgentsButSendsAndDeletesNothing() async throws {
        let agent = try await savedAgent()
        let gone = try store.create(draft("Gone")).id
        await store.sync()
        try store.delete(gone)
        signOut()
        #expect(store.syncState == .signedOut && !store.belongsToAnotherAccount(agent.id))
        try await signIn("user_b")
        #expect(store.agents.map(\.id) == [agent.id] && store.belongsToAnotherAccount(agent.id))
        try store.pause(agent.id)
        #expect(throws: AgentStoreError.otherAccount) { try store.startSaving(agent.id) }
        await #expect(throws: AgentStoreError.otherAccount) { try await store.setCredential("s", hint: nil, for: agent.id) }
        try store.stopSaving(agent.id, deletingCopy: true)
        await store.sync()
        #expect(agent.isCopyDeletionPending && agent.accountID == "user_a")
        #expect(server.name(of: agent.id) == "Bot" && server.name(of: gone) == "Gone", "the deletes wait for their account")
        signOut()
        try await signIn("user_a")
        #expect(server.name(of: agent.id) == nil && server.name(of: gone) == nil && agent.accountID == nil)
    }

    @Test func sharedMemoryStaysWithItsAccount() async throws {
        let agent = try await savedAgent()
        try store.addMemory("Lives in Hue", scope: .user, for: agent.id)
        try store.addMemory("Likes tea", for: agent.id)
        signOut()
        #expect(store.memory(for: agent.id).map(\.text) == ["Likes tea"], "nobody is signed in, so it is nobody's to use")
        let local = try store.create(draft("Local", sync: false))
        try store.addMemory("The device is a tablet", scope: .user, for: local.id)
        try await signIn("user_b")
        #expect(store.memory(for: local.id).map(\.text) == ["The device is a tablet"])
        try store.startSaving(local.id)
        try store.addMemory("Lives in Hue", scope: .user, for: local.id)
        #expect(store.memory(for: local.id).count == 2, "what A shared is not even a duplicate for B")
        signOut()
        try await signIn("user_a")
        #expect(Set(store.memory(for: agent.id).map(\.text)) == ["Lives in Hue", "Likes tea"])
    }

    /// Signed in, but no session answered yet, so the app does not know as whom.
    @Test func whatWasMadeForAnAccountThatNeverBecameKnownTurnsLocal() async throws {
        let agent = try store.create(draft())
        try store.addMemory("Lives in Hue", scope: .user, for: agent.id)
        let gone = try store.create(draft("Gone"))
        try store.addMemory("Has a cat", scope: .user, for: gone.id)
        try store.delete(gone.id)
        #expect(agent.accountID == AgentOwner.unclaimed && store.memory(for: agent.id).count == 2)
        signOut()
        #expect(agent.accountID == nil && !agent.setup.sync && store.agents.map(\.id) == [agent.id])
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).map(\.scope) == [.agent])
        try await signIn("user_b")
        #expect(server.name(of: agent.id) == nil && store.memory(for: agent.id).map(\.text) == ["Lives in Hue"])
        #expect(throws: AgentStoreError.memoryDuplicate) { try store.addMemory("lives in hue", for: agent.id) }
    }

    @Test func theAccountIsKnownOfflineAfterItsFirstSync() async throws {
        let hints = try #require(UserDefaults(suiteName: "agents-\(UUID().uuidString)"))
        let api = server.makeAPI()
        let first = AgentStore(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { [server] in server.session() }),
            tokens: FakeTokens("sk-ar-test"), hints: hints, context: context)
        first.isSignedIn = { true }
        await first.sync()
        let second = AgentStore(hints: hints, context: context)
        second.isSignedIn = { true }
        #expect(try second.create(draft()).accountID == "user_a")
        second.accountChanged(signedIn: false)
        #expect(hints.string(forKey: AgentStore.accountHintKey) == nil)
    }

    @Test func anAccountThatSignsInDuringASyncGetsItsOwn() async throws {
        server.put("a")
        server.signIn("user_b")
        server.put("b")
        server.signIn("user_a")
        let store = store
        server.beforeNext("GET a") { server in
            server.signIn("user_b")
            DispatchQueue.main.sync { MainActor.assumeIsolated { store.accountChanged(signedIn: true) } }
        }
        await store.sync()
        #expect(Set(store.agents.map(\.id)) == ["a", "b"])
        #expect(store.agent("a")?.accountID == "user_a" && store.agent("b")?.accountID == "user_b")
    }

    @Test func anAgentMarkedAsSavedWithoutAnAccountIsLocal() throws {
        let agent = AgentInstanceRecord.make(from: AgentInstanceDTO(id: "a", name: "Bot", updatedAt: 1))
        let deleted = AgentInstanceRecord(id: "b", name: "Gone", isDirty: true, deletedAt: now)
        context.insert(agent)
        context.insert(deleted)
        context.insert(AgentMemoryItem(agentID: "a", scope: .agent, kind: "fact", text: "Likes tea", source: .user))
        store.attach(context)
        #expect(store.agents.map(\.id) == ["a"] && !agent.setup.sync && agent.base == nil)
        // Outside the macro: a lone `allSatisfy` in `#expect` counts as a call that can throw.
        let isLocal = store.memory(for: "a").allSatisfy(\.isLocalOnly)
        #expect(isLocal)
        signOut()
        #expect(throws: AgentStoreError.signInFirst) { try store.startSaving("a") }
    }

    // MARK: - Credential

    @Test func aCredentialGoesToTheServerAndOnlyItsHintStays() async throws {
        let api = StubbedAPI { request in
            let body = (try? JSONSerialization.jsonObject(with: agentRequestBody(request))) as? [String: String]
            let isRight = request.httpMethod == "PUT" && request.url?.path == "/api/v1/agent/instances/a1/auth"
                && body == ["secret": "sk-secret", "hint": "hint"]
            return StubRegistry.Reply(status: isRight ? 200 : 400, body: Data("{}".utf8))
        }
        let store = AgentStore(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { agentSession("user_a") }),
            tokens: FakeTokens("sk-ar-test"), context: context)
        let agent = AgentInstanceRecord.make(from: AgentInstanceDTO(id: "a1", name: "Bot"))
        agent.accountID = "user_a"
        context.insert(agent)
        await #expect(throws: AgentStoreError.signInFirst) { try await store.setCredential("sk-secret", hint: nil, for: "a1") }
        store.isSignedIn = { true }
        try await store.setCredential("sk-secret", hint: "hint", for: "a1")
        #expect(agent.authConfigured && agent.authHint == "hint")
        await #expect(throws: AnyRouterError.self) { try await store.setCredential("wrong", hint: nil, for: "a1") }
        #expect(agent.authHint == "hint")
        let local = try store.create(draft(sync: false))
        await #expect(throws: AgentStoreError.notSaved) { try await store.setCredential("sk-secret", hint: nil, for: local.id) }
        agent.accountID = "user_b"
        await #expect(throws: AgentInstancesClient.AccountChanged()) {
            try await store.setCredential("sk-secret", hint: nil, for: "a1")
        }
    }

    // MARK: - Chat and runs

    @Test func anAgentHasOneChatThatSpeaksWithItsPresentSetup() throws {
        var form = draft()
        form.setup.goal = "Sum up the news"
        form.modelRef = nil
        let agent = try store.create(form, now: now)
        let id = try store.openThread(for: agent.id, now: now)
        let thread = try #require(try context.fetch(FetchDescriptor<ThreadRecord>()).first)
        #expect(thread.id == id && thread.title == "Bot" && thread.titleSource == .user && thread.modelID == "apple/foundation")
        #expect(thread.instructions?.contains("Sum up the news") == true)
        #expect(store.badge(for: thread) == AgentBadge(name: "Bot", icon: nil) && store.badge(for: ThreadRecord()) == nil)
        form.setup.goal = "Only sports"
        try store.update(agent.id, with: form)
        #expect(try store.openThread(for: agent.id) == id)
        #expect(thread.instructions?.contains("Only sports") == true)
        let newer = ThreadRecord(title: "Newer", createdAt: now.addingTimeInterval(60))
        newer.agentID = agent.id
        context.insert(newer)
        #expect(try store.openThread(for: agent.id) == newer.id)
        (thread.isArchived, newer.isArchived) = (true, true)
        let fresh = try store.openThread(for: agent.id)
        #expect(fresh != id && fresh != newer.id, "an archived chat stays away")
    }

    @Test func aRunThatWaitsIsCountedUntilItIsStopped() throws {
        let agent = try store.create(draft())
        for offset in 0..<2 {
            let run = AgentInstanceRun(id: "r\(offset)", agentID: agent.id, trigger: .manual, now: now.addingTimeInterval(Double(offset)))
            run.status = .waitingApproval
            run.isDirty = false
            context.insert(run)
        }
        store.attach(context)
        #expect(store.waitingCount == 1 && store.waitingAgentIDs == [agent.id], "agents are counted, not runs")
        #expect(store.runs(for: agent.id).map(\.id) == ["r1", "r0"])
        try store.stopRun("r0", now: now)
        try store.stopRun("r1", now: now)
        let run = try #require(store.runs(for: agent.id).first)
        #expect(store.waitingCount == 0 && run.status == .cancelled && run.endedAt == now && run.isDirty)
        try store.stopRun("r1", now: now.addingTimeInterval(9))
        #expect(run.endedAt == now, "a run that is over does not change")
        #expect(throws: AgentStoreError.notFound) { try store.stopRun("r9") }
    }

    /// Demo data and previews have no runner. The button must not look as if something had started.
    @Test func runNowSaysThatItCannotRunWithoutARunner() async throws {
        let agent = try store.create(draft())
        #expect(!store.canRunNow)
        await #expect(throws: AgentStoreError.cannotRunYet) { try await store.runNow(agent.id) }
        try store.pause(agent.id)
        await #expect(throws: AgentStoreError.paused) { try await store.runNow(agent.id) }
        #expect(store.runs(for: agent.id).isEmpty)
    }

    // MARK: - Memory

    @Test func memoryIsPerAgentUnlessItIsShared() throws {
        let one = try store.create(draft("One"))
        let two = try store.create(draft("Two"))
        try store.addMemory(" Likes tea ", for: one.id, now: now)
        try store.addMemory("Lives in Hue", scope: .user, source: .agent, for: one.id, now: now.addingTimeInterval(1))
        #expect(store.memory(for: one.id).map(\.text) == ["Lives in Hue", "Likes tea"])
        #expect(store.memory(for: two.id).map(\.text) == ["Lives in Hue"])
        #expect(throws: AgentStoreError.memoryDuplicate) { try store.addMemory("lives in Huế", for: two.id) }
        #expect(throws: AgentStoreError.memoryEmpty) { try store.addMemory(" \n", for: one.id) }
        #expect(throws: AgentStoreError.tooLong(limit: 2_000)) {
            try store.addMemory(String(repeating: "a", count: 2_001), for: one.id)
        }
    }

    @Test func anEditedMemoryBecomesTheUsersOwn() throws {
        let agent = try store.create(draft())
        let item = try store.addMemory("Likes tea", source: .agent, for: agent.id)
        try store.addMemory("Has a cat", for: agent.id)
        item.isDirty = false
        try store.editMemory(item, text: "Likes TEA", now: now)
        #expect(item.text == "Likes TEA" && item.source == .user && item.isDirty && item.updatedAt == now)
        #expect(throws: AgentStoreError.memoryDuplicate) { try store.editMemory(item, text: "has a cat") }
    }

    @Test func aDeletedMemoryLosesItsTextAtOnce() throws {
        let saved = try store.create(draft())
        let item = try store.addMemory("Likes tea", for: saved.id)
        try store.deleteMemory(item, now: now)
        #expect(item.text.isEmpty && item.deletedAt == now && store.memory(for: saved.id).isEmpty, "the server still has to hear")
        let local = try store.create(draft(sync: false))
        try store.deleteMemory(try store.addMemory("Has a cat", for: local.id))
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 1)
    }

    @Test func memoryHasALimit() throws {
        let agent = try store.create(draft())
        for index in 0..<AgentLimits.memoryItems {
            context.insert(AgentMemoryItem(agentID: agent.id, scope: .agent, kind: "fact", text: "Fact \(index)", source: .agent))
        }
        #expect(throws: AgentStoreError.memoryFull) { try store.addMemory("One more", for: agent.id) }
        try store.addMemory("One for all agents", scope: .user, for: agent.id)
    }

    // MARK: - Schedules

    @Test func aScheduleIsCheckedBeforeItIsKept() throws {
        let agent = try store.create(draft())
        let record = try store.addSchedule(schedule(), for: agent.id, now: now)
        #expect(record.prompt == "Look for news" && store.schedules(for: agent.id).map(\.id) == [record.id])
        var empty = schedule()
        empty.prompt = " "
        #expect(throws: AgentStoreError.promptMissing) { try store.addSchedule(empty, for: agent.id) }
        empty.prompt = String(repeating: "a", count: 4_001)
        #expect(throws: AgentStoreError.tooLong(limit: 4_000)) { try store.addSchedule(empty, for: agent.id) }
        (empty.prompt, empty.title) = ("Look", String(repeating: "a", count: 121))
        #expect(throws: AgentStoreError.tooLong(limit: 120)) { try store.addSchedule(empty, for: agent.id) }
        #expect(throws: AgentStoreError.scheduleInvalid) { try store.addSchedule(schedule(.interval(minutes: 5)), for: agent.id) }
        for _ in 1..<AgentLimits.schedules { try store.addSchedule(schedule(), for: agent.id) }
        #expect(throws: AgentStoreError.schedulesFull) { try store.addSchedule(schedule(), for: agent.id) }
    }

    @Test func aChangedTimeStartsFromNow() throws {
        let agent = try store.create(draft())
        let past = now.addingTimeInterval(60)
        let record = try store.addSchedule(schedule(.once(past)), for: agent.id, now: now)
        let later = now.addingTimeInterval(3_600)
        var form = try #require(AgentScheduleDraft(record))
        #expect(form.rule == .once(past) && form.timeZoneID == "UTC" && form.isEnabled)
        form.title = "Renamed"
        try store.updateSchedule(record, with: form, now: later)
        #expect(record.title == "Renamed" && record.activeFrom == now, "a new title moves no time, and a past one may stay")
        form.isEnabled = false
        try store.updateSchedule(record, with: form, now: later)
        #expect(record.nextDue(at: later) == nil && record.activeFrom == now)
        #expect(record.hasPassed(at: later) && !record.hasPassed(at: now))
        #expect(throws: AgentStoreError.timePassed) { try store.turnOn(record, now: later) }
        #expect(!record.isEnabled && record.activeFrom == now, "it would be on and never run")
        form.isEnabled = true
        form.rule = .once(later.addingTimeInterval(60))
        try store.updateSchedule(record, with: form, now: later)
        #expect(record.isEnabled && record.nextDue(at: later) == later.addingTimeInterval(60), "a new time makes it run again")
        form.isEnabled = false
        try store.updateSchedule(record, with: form, now: later)
        form.isEnabled = true
        try store.updateSchedule(record, with: form, now: later.addingTimeInterval(1))
        #expect(record.activeFrom == later.addingTimeInterval(1), "what passed while it was off does not run")
        form.rule = .daily(hour: 8, minute: 0)
        try store.updateSchedule(record, with: form, now: later.addingTimeInterval(5))
        #expect(record.rule == .daily(hour: 8, minute: 0) && record.activeFrom == later.addingTimeInterval(5))
        form.rule = .once(now)
        #expect(throws: AgentStoreError.scheduleInvalid) { try store.updateSchedule(record, with: form, now: later) }
        record.ruleJSON = nil
        #expect(AgentScheduleDraft(record) == nil, "a form never replaces a rule it could not show")
    }

    @Test func aDeletedScheduleWaitsOnlyWhenTheServerMayHaveIt() throws {
        let saved = try store.create(draft())
        let waiting = try store.addSchedule(schedule(), for: saved.id)
        try store.deleteSchedule(waiting, now: now)
        #expect(waiting.deletedAt == now && store.schedules(for: saved.id).isEmpty)
        let local = try store.create(draft(sync: false))
        try store.deleteSchedule(try store.addSchedule(schedule(), for: local.id))
        #expect(try context.fetch(FetchDescriptor<AgentScheduleRecord>()).map(\.id) == [waiting.id])
    }

    // MARK: - Words

    @Test func everyErrorSaysWhatToDo() {
        let errors: [AgentStoreError] = [
            .notReady, .notFound, .nameMissing, .tooLong(limit: 120), .memoryEmpty, .memoryDuplicate, .memoryFull, .promptMissing,
            .schedulesFull, .scheduleInvalid, .timePassed, .paused, .cannotRunYet, .notSaved, .signInFirst, .otherAccount, .accountUnknown,
            .setupTooLong, .busy, .waitsForAnswer, .dailyLimit(24), .model(.offline), .couldNotStart("No model."),
            .toolsMissing(["web_search"]),
        ]
        #expect(Set(errors.map(\.localizedDescription)).count == errors.count)
        #expect(AgentStoreError.tooLong(limit: 120).localizedDescription.contains("120"))
    }

    @Test func theInstructionsNameTheAgentItsGoalAndItsWay() {
        var setup = AgentConfig()
        let who = "You are Bot, a bot that works for the user over many conversations."
        #expect(AgentPromptLogic.instructions(name: "Bot", setup: setup) == who + "\n\n" + AgentPromptLogic.manner)
        #expect(AgentPromptLogic.instructions(name: "Bot", setup: setup, talks: false) == who)
        setup.goal = " Sum up the news "
        setup.instructions = "Be short"
        let text = AgentPromptLogic.instructions(name: "Bot", setup: setup)
        #expect(text.hasSuffix("serve:\nSum up the news\n\nHow to work:\nBe short"), "the user's words come last, so they win")
    }

    /// These are read with every message of a bot, so they change only on purpose.
    @Test func theWordsThatABotReadsAreTheGoldenTexts() {
        let manner = "Work as the user's personal assistant. Result first, in a few short sentences. "
            + "Take clear next steps unasked and finish what you started; say what is not done. "
            + "Ask before sending, publishing, deleting or spending money, unless the user just asked for it. "
            + "If only the user can decide, ask one short question with 2 to 5 options. "
            + "Never ask for what this chat, your goal, notes or schedules already say. "
            + "Put what you read in your own words; never paste a page, its field names or \"(none)\"."
        #expect(AgentPromptLogic.manner == manner)
        #expect(TokenCountLogic.estimate(AgentPromptLogic.manner) <= 165)
        let task = "This chat is one task that you do on your own while the user does other things. "
            + "First call task_update with 2 to 6 short steps, and again with all steps each time one is done. "
            + "Take each clear next step until the task is done. "
            + "When only the user can decide, call it with one question and end your reply. "
            + "When the user should look at the result, call it with review. End with the result and what is not done."
        #expect(AgentTaskLogic.instructions == task)
        #expect(AgentTaskLogic.continuePrompt == "Go on with the task. Check what is done, do only what is missing, and finish it.")
        #expect(AgentRunnerLogic.manualPrompt
            == "Work on your goal now and take the clear next step. Then report the result, what is not done and what needs me.")
        #expect(AgentPromptLogic.scheduledRunNote
            == "This message is a scheduled run and the user is away. Report only what is new since your last report, or what needs the user.")
        #expect(AgentPromptLogic.nothingNewNote == "If there is neither, call nothing_new and write nothing.")
    }

    @Test func aBotKnowsItsSchedulesInAFewShortLines() {
        #expect(AgentPromptLogic.schedules([]) == nil)
        let long = String(repeating: "x", count: 500)
        let many: [(String, String)] = [("Every day", "Look for\nnews")] + Array(repeating: ("Every hour", long), count: 9)
        let text = AgentPromptLogic.schedules(many)
        let lines = text?.split(separator: "\n") ?? []
        #expect(lines.first.map(String.init) == AgentPromptLogic.schedulesHeading && lines.dropFirst().first == "- Every day: Look for news")
        #expect(lines.count == 1 + AgentPromptLogic.schedulesShown && lines.allSatisfy { $0.count < 150 })
    }
}

import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentPartsSyncTests {
    private let server = AgentServerDouble()
    private let context: ModelContext
    private let daily: JSONValue = .object(["kind": .string("daily"), "hour": .number(8), "minute": .number(0)])

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func sync(_ account: String = "user_a") async throws {
        server.signIn(account)
        let api = server.makeAPI()
        try await AgentSyncer(
            client: AgentInstancesClient(config: api.config, session: api.session, sessionToken: { [server] in server.session() }),
            tokens: FakeTokens("sk-ar-test"), context: context, account: account).run()
    }

    private func item(_ id: String) throws -> AgentMemoryItem? {
        try context.fetch(FetchDescriptor<AgentMemoryItem>()).first { $0.id == id }
    }

    private func schedule(_ id: String) throws -> AgentScheduleRecord? {
        try context.fetch(FetchDescriptor<AgentScheduleRecord>()).first { $0.id == id }
    }

    private func run(_ id: String) throws -> AgentInstanceRun? {
        try context.fetch(FetchDescriptor<AgentInstanceRun>()).first { $0.id == id }
    }

    private func fact(_ text: String, scope: String = "agent") -> [String: JSONValue] {
        ["scope": .string(scope), "kind": .string("fact"), "text": .string(text), "source": .string("agent")]
    }

    private func wire(_ prompt: String, enabled: Bool = true) -> [String: JSONValue] {
        ["title": .string("Daily"), "prompt": .string(prompt), "rule": daily, "timezone": .string("UTC"), "enabled": .bool(enabled)]
    }

    @discardableResult
    private func remember(_ id: String, _ text: String, scope: AgentMemoryScope = .agent) -> AgentMemoryItem {
        let item = AgentMemoryItem(
            id: id, agentID: "a", scope: scope, kind: "fact", text: text, source: .user, accountID: scope == .user ? "user_a" : nil)
        context.insert(item)
        return item
    }

    @discardableResult
    private func plan(_ id: String) -> AgentScheduleRecord {
        let schedule = AgentScheduleRecord(
            id: id, agentID: "a", title: "Daily", prompt: "Look", rule: .daily(hour: 8, minute: 0), timeZoneID: "UTC")
        context.insert(schedule)
        return schedule
    }

    @discardableResult
    private func record(_ id: String, _ status: AgentInstanceRunStatus, schedule: String? = nil, due: Date? = nil) -> AgentInstanceRun {
        let run = AgentInstanceRun(
            id: id, agentID: "a", trigger: schedule == nil ? .manual : .schedule, scheduleID: schedule, dueAt: due)
        run.status = status
        context.insert(run)
        return run
    }

    // MARK: - Memory

    @Test func memoryGoesBothWaysAndIsReadFromWhereItWasLeft() async throws {
        server.put("a")
        server.putPart("memory", "theirs", of: "a", fact("Likes tea"))
        server.putPart("memory", "shared", of: "a", fact("Lives in Hue", scope: "user"))
        try await sync()
        let theirs = try #require(try item("theirs"))
        #expect(theirs.text == "Likes tea" && theirs.source == .agent && theirs.agentID == "a" && !theirs.isDirty)
        #expect(try item("shared")?.scope == .user && item("shared")?.accountID == "user_a")

        remember("mine", "Has a cat")
        remember("both", "Speaks Vietnamese", scope: .user)
        theirs.text = "Likes coffee"
        (theirs.isDirty, theirs.updatedAt) = (true, Date())
        try await sync()
        #expect(server.part("memory", "mine")?["text"] == .string("Has a cat"))
        #expect(server.part("memory", "both")?["agent"] == .null && server.part("memory", "both")?["text"] == .string("Speaks Vietnamese"))
        #expect(server.part("memory", "theirs")?["text"] == .string("Likes coffee"))
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).allSatisfy { !$0.isDirty && $0.baseUpdatedAt != nil })

        let sent = server.partRequests.count
        try await sync()
        #expect(Set(server.partRequests.dropFirst(sent)) == ["GET a/schedules", "GET a/memory", "GET a/runs"], "nothing to send")
    }

    /// AnyRouter does not keep what an item's writer had read. A mark made here stays, and the text of another device has none.
    @Test func theMarkOfOutsideTextStaysOnThisDevice() async throws {
        server.put("a")
        server.putPart("memory", "read", of: "a", fact("From a page"))
        server.putPart("memory", "own", of: "a", fact("Said by the user"))
        try await sync()
        let read = try #require(try item("read")), own = try #require(try item("own"))
        #expect(read.readOutside == nil && read.mayHoldOutsideText, "nobody says what the other device had read")
        (read.readOutside, own.readOutside) = (true, false)
        server.putPart("memory", "read", of: "a", fact("From a page, shorter"))
        server.putPart("memory", "own", of: "a", fact("Changed elsewhere"))
        try await sync()
        #expect(read.text == "From a page, shorter" && read.readOutside == true)
        #expect(own.text == "Changed elsewhere" && own.readOutside == nil)
    }

    /// A read of what changed looks a minute further back, so recent items come again and again.
    @Test func recentItemsThatComeAgainChangeNothing() async throws {
        server.put("a")
        server.putPart("memory", "same", of: "a", fact("Likes tea"))
        server.putPart("memory", "edited", of: "a", fact("old"))
        server.putPart("memory", "gone", of: "a", fact("Old"))
        server.deletePart("memory", "gone")
        try await sync()
        let same = try #require(try item("same"))
        let edited = try #require(try item("edited"))
        let (updatedAt, version) = (same.updatedAt, same.baseUpdatedAt)
        // An older clock than the server's: the edit still counts, for the version that comes again is the one it was made on.
        (edited.text, edited.isDirty, edited.updatedAt) = ("mine", true, .distantPast)
        try await sync()
        #expect(same.text == "Likes tea" && same.updatedAt == updatedAt && same.baseUpdatedAt == version && !same.isDirty)
        #expect(edited.text == "mine" && server.part("memory", "edited")?["text"] == .string("mine"))
        #expect(try item("gone") == nil)
        let sent = server.partRequests.count
        try await sync()
        #expect(!server.partRequests.dropFirst(sent).contains { !$0.hasPrefix("GET") }, "nothing is sent back")
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 2)
    }

    /// AnyRouter keeps only the newest markers of deleted items, and for 90 days. After a long time away the device compares.
    @Test func aDeviceThatWasAwayTooLongReadsEverything() async throws {
        server.put("a")
        for id in ["kept", "gone", "edited", "shared"] {
            server.putPart("memory", id, of: "a", fact(id, scope: id == "shared" ? "user" : "agent"))
        }
        try await sync()
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        let edited = try #require(try item("edited"))
        (edited.text, edited.isDirty, edited.updatedAt) = ("mine", true, Date())
        remember("new", "Never sent")
        for id in ["gone", "edited", "shared"] { server.forgetPart("memory", id) }
        server.refuse("PUT a/memory/new", status: 400)
        await #expect(throws: AnyRouterError.self) { try await sync() }
        #expect(try item("gone") != nil, "a read of the changes cannot tell")
        agent.memoryListedAt = Date(timeIntervalSinceNow: -AgentPartsSyncer.fullReadEvery - 60)
        edited.isDirty = true
        server.forgetPart("memory", "edited")
        await #expect(throws: AnyRouterError.self) { try await sync() }
        #expect(try item("gone") == nil && item("shared") == nil && item("kept") != nil)
        #expect(try item("new")?.isDirty == true, "one that AnyRouter never had is not missing")
        #expect(edited.text == "mine" && server.part("memory", "edited")?["text"] == .string("mine"), "an edit that was not sent stays")
        let listedAt = try #require(agent.memoryListedAt)
        #expect(abs(listedAt.timeIntervalSinceNow) < 60)
    }

    /// The shared items may have gone with the last agent and not because somebody deleted them, so they stay.
    @Test func aFullReadKeepsTheSharedItemsThatWentWithTheLastAgent() async throws {
        server.put("a")
        for id in ["one", "two"] { server.putPart("memory", id, of: "a", fact(id, scope: "user")) }
        try await sync()
        server.remove("a")
        server.put("b")
        server.putPart("memory", "two", of: "b", fact("two", scope: "user"))
        try await sync()
        let one = try #require(try item("one"))
        #expect(one.isLocalOnly && one.baseUpdatedAt == nil && one.text == "one")
        #expect(try item("two")?.isLocalOnly == false)
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        agent.memoryListedAt = .distantPast
        try await sync()
        #expect(try item("one") != nil && server.part("memory", "one") == nil, "a later full read does not undo that")
    }

    @Test func aFullReadThatDoesNotEndRemovesNothing() async throws {
        server.put("a")
        server.putPart("memory", "m", of: "a", fact("Likes tea"))
        try await sync()
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        agent.memoryListedAt = .distantPast
        server.forgetPart("memory", "m")
        server.neverFinishTheParts()
        try await sync()
        #expect(try item("m") != nil && agent.memoryListedAt == .distantPast)
        server.neverFinishTheParts(false)
        try await sync()
        #expect(try item("m") == nil)
    }

    /// As many deleted items as AnyRouter remembers: there may have been more.
    @Test func soManyDeletesLeadToAFullRead() async throws {
        server.put("a")
        server.putPart("memory", "first", of: "a", fact("Likes tea"))
        try await sync()
        server.forgetPart("memory", "first")
        for index in 0..<AgentPartsSyncer.keptDeletes {
            server.putPart("memory", "m\(index)", of: "a", fact("x"))
            server.deletePart("memory", "m\(index)")
        }
        try await sync()
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 0)
    }

    /// A read that stops at its page limit goes on with the next sync, and AnyRouter may forget deletes in between.
    @Test func deletesAreCountedUntilAReadGetsToTheEnd() async throws {
        server.put("a")
        server.putPart("memory", "first", of: "a", fact("Likes tea"))
        try await sync()
        server.forgetPart("memory", "first")
        for index in 0..<800 { server.putPart("memory", "n\(index)", of: "a", fact("Fact \(index)")) }
        for index in 0..<AgentPartsSyncer.keptDeletes {
            server.putPart("memory", "m\(index)", of: "a", fact("x"))
            server.deletePart("memory", "m\(index)")
        }
        try await sync()
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        #expect(try agent.memoryDeletes > 0 && agent.memoryDeletes < AgentPartsSyncer.keptDeletes && item("first") != nil)
        try await sync()
        #expect(try agent.memoryDeletes == 0 && item("first") == nil && item("n799") != nil)
    }

    @Test func whatIsTooLargeIsSentOnceForEachEdit() async throws {
        server.put("a")
        let note = remember("m", "Long")
        let daily = plan("s")
        let ended = record("r", .done)
        remember("n", "Short")
        let writes = ["PUT a/memory/m", "PUT a/schedules/s", "POST a/runs"]
        for write in writes { server.refuse(write, status: 413, code: "request_too_large") }
        try await sync()
        try await sync()
        for write in writes { #expect(server.partRequests.filter { $0 == write }.count == 1, "\(write)") }
        #expect(note.isTooLarge && daily.isTooLarge && ended.isTooLarge && note.text == "Long")
        #expect(server.part("memory", "n") != nil, "the others go on")
        for write in writes { server.refuse(write, status: nil) }
        let later = Date().addingTimeInterval(1)
        (note.updatedAt, daily.updatedAt, ended.updatedAt) = (later, later, later)
        try await sync()
        #expect(!note.isDirty && !daily.isDirty && !ended.isDirty)
        #expect(server.part("memory", "m") != nil && server.part("schedules", "s") != nil && server.part("runs", "r") != nil)
    }

    @Test func aDeleteGoesBothWays() async throws {
        server.put("a")
        server.putPart("memory", "here", of: "a", fact("One"))
        server.putPart("memory", "there", of: "a", fact("Two"))
        try await sync()
        let here = try #require(try item("here"))
        (here.text, here.deletedAt, here.isDirty) = ("", Date(), true)
        let never = remember("never", "")
        never.deletedAt = Date()
        server.deletePart("memory", "there")
        try await sync()
        #expect(server.part("memory", "here")?["text"] == .string(""))
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 0, "one the server never had goes too")
        try await sync()
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 0, "a deleted item does not come back")
    }

    @Test func theLaterOfTwoEditsStays() async throws {
        server.put("a")
        server.putPart("memory", "early", of: "a", fact("old"))
        server.putPart("memory", "late", of: "a", fact("old"))
        server.putPart("memory", "undone", of: "a", fact("old"))
        try await sync()
        // The server's clock stands near 1970: an edit at 1970 is before its next write, one of today is after it.
        for (id, date) in [("early", Date.distantPast), ("late", Date()), ("undone", Date.distantPast)] {
            let local = try #require(try item(id))
            (local.text, local.isDirty, local.updatedAt) = ("mine", true, date)
        }
        server.putPart("memory", "early", of: "a", fact("theirs"))
        server.putPart("memory", "late", of: "a", fact("theirs"))
        server.deletePart("memory", "undone")
        try await sync()
        #expect(try item("early")?.text == "theirs" && item("late")?.text == "mine")
        #expect(try item("undone") == nil)
        #expect(server.part("memory", "late")?["text"] == .string("mine"))
    }

    /// AnyRouter refuses an edit of a deleted item, whichever came last.
    @Test func aDeleteElsewhereWinsOverAnEditHere() async throws {
        server.put("a")
        for id in ["before", "during"] {
            server.putPart("memory", id, of: "a", fact("old"))
            server.putPart("schedules", id, of: "a", wire("old"))
        }
        try await sync()
        for id in ["before", "during"] {
            let local = try #require(try item(id))
            (local.text, local.isDirty, local.updatedAt) = ("mine", true, Date())
            let plan = try #require(try schedule(id))
            (plan.prompt, plan.isDirty, plan.updatedAt) = ("mine", true, Date())
        }
        for kind in ["memory", "schedules"] {
            server.deletePart(kind, "before")
            server.beforeNext("PUT a/\(kind)/during") { $0.deletePart(kind, "during") }
        }
        try await sync()
        #expect(try context.fetchCount(FetchDescriptor<AgentMemoryItem>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<AgentScheduleRecord>()) == 0)
        #expect(server.part("memory", "during")?["text"] == .string(""))
    }

    /// AnyRouter deletes the shared items with the last agent. This device keeps what it has, for itself.
    @Test(arguments: [true, false])
    func sharedItemsStayHereAfterTheLastAgent(_ isDeletedHere: Bool) async throws {
        server.put("a")
        server.put("b")
        let shared = remember("shared", "Lives in Hue", scope: .user)
        let dropped = remember("dropped", "Old", scope: .user)
        try await sync()
        server.remove("b")
        try await sync()
        #expect(shared.baseUpdatedAt != nil && !shared.isLocalOnly, "one agent is left")
        (dropped.text, dropped.deletedAt) = ("", Date())
        if isDeletedHere {
            let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
            (agent.deletedAt, agent.isDirty) = (Date(), true)
        } else {
            server.remove("a")
        }
        try await sync()
        #expect(shared.text == "Lives in Hue" && shared.isLocalOnly && shared.baseUpdatedAt == nil)
        #expect(try item("dropped") == nil && server.part("memory", "shared") == nil)
        server.put("c")
        try await sync()
        #expect(server.part("memory", "shared") == nil && shared.accountID == "user_a", "nor is it sent with a later agent")
    }

    @Test func anEditMadeWhileTheAnswerWasOutIsSentNextTime() async throws {
        server.put("a")
        let item = remember("m", "One")
        let plan = plan("s")
        try await sync()
        (item.text, item.isDirty) = ("Two", true)
        (plan.prompt, plan.isDirty) = ("Two", true)
        server.beforeNext("PUT a/memory/m") { _ in
            DispatchQueue.main.sync { MainActor.assumeIsolated { try? self.item("m")?.text = "Three" } }
        }
        server.beforeNext("PUT a/schedules/s") { _ in
            DispatchQueue.main.sync { MainActor.assumeIsolated { try? self.schedule("s")?.prompt = "Three" } }
        }
        try await sync()
        #expect(item.isDirty && server.part("memory", "m")?["text"] == .string("Two"))
        #expect(plan.isDirty && server.part("schedules", "s")?["prompt"] == .string("Two"))
        try await sync()
        #expect(!item.isDirty && server.part("memory", "m")?["text"] == .string("Three"))
        #expect(!plan.isDirty && server.part("schedules", "s")?["prompt"] == .string("Three"))
    }

    // MARK: - Schedules

    @Test func schedulesGoBothWaysAndCountFromTheServersTime() async throws {
        server.put("a")
        server.putPart("schedules", "theirs", of: "a", wire("Look"))
        plan("mine")
        try await sync()
        let theirs = try #require(try schedule("theirs"))
        #expect(theirs.rule == .daily(hour: 8, minute: 0) && theirs.isEnabled && !theirs.isDirty)
        #expect(theirs.activeFrom == theirs.updatedAt, "what passed before this device knew it does not run here")
        let mine = try #require(try schedule("mine"))
        let created = try #require(server.part("schedules", "mine")?["createdAt"]?.number)
        #expect(mine.createdAt == AgentInstanceClock.date(fromMillis: Int64(created)) && !mine.isDirty)
        #expect(server.part("schedules", "mine")?["rule"] == daily)

        let firstStart = theirs.activeFrom
        server.putPart("schedules", "theirs", of: "a", wire("Look again"))
        try await sync()
        #expect(theirs.prompt == "Look again" && theirs.activeFrom == firstStart)
        server.putPart("schedules", "theirs", of: "a", wire("Look again", enabled: false))
        try await sync()
        #expect(!theirs.isEnabled && theirs.activeFrom == firstStart)
        server.putPart("schedules", "theirs", of: "a", wire("Look again"))
        try await sync()
        #expect(theirs.isEnabled && theirs.activeFrom == theirs.updatedAt)
    }

    @Test func deletedSchedulesGoAndARunOnEitherDeviceCounts() async throws {
        server.put("a")
        for id in ["here", "there", "old", "both"] { server.putPart("schedules", id, of: "a", wire("Look")) }
        server.deletePart("schedules", "there")
        try await sync()
        #expect(try schedule("there") == nil && schedule("old") != nil)
        let here = try #require(try schedule("here"))
        (here.deletedAt, here.isDirty) = (Date(), true)
        let both = try #require(try schedule("both"))
        (both.title, both.isDirty, both.updatedAt) = ("Mine", true, Date())
        both.lastRunAt = Date(timeIntervalSince1970: 5)
        server.putPart("schedules", "both", of: "a", ["lastRunAt": .number(9_000)])
        server.deletePart("schedules", "old")
        try await sync()
        #expect(try schedule("here") == nil && schedule("old") == nil)
        #expect(both.title == "Mine" && both.lastRunAt == Date(timeIntervalSince1970: 9))
        #expect(server.part("schedules", "both")?["title"] == .string("Mine"))
        server.forgetParts("schedules")
        try await sync()
        #expect(try context.fetchCount(FetchDescriptor<AgentScheduleRecord>()) == 0, "deleted so long ago that no marker is left")
    }

    /// What is left of a deleted schedule looks like one for 1970. It is never shown, planned or run, known here or not.
    @Test func theRestOfADeletedScheduleIsNoSchedule() async throws {
        server.put("a")
        for id in ["known", "unknown"] { server.putPart("schedules", id, of: "a", wire("Look")) }
        server.deletePart("schedules", "unknown")
        try await sync()
        #expect(try schedule("known") != nil && schedule("unknown") == nil)
        server.deletePart("schedules", "known")
        let left = try #require(server.part("schedules", "known"))
        #expect(left["rule"] == .object(["kind": .string("once"), "at": .number(0)]) && left["enabled"] == .bool(false))
        #expect(left["title"] == .string("") && left["prompt"] == .string("") && left["timezone"] == .string("UTC"))
        try await sync()
        let store = AgentStore(context: context)
        #expect(store.schedules(for: "a").isEmpty && store.dueRuns(at: Date()).isEmpty && store.nextDue(for: "a") == nil)
    }

    /// A newer app may write a rule this one cannot read. It never runs here, and an edit does not lose it.
    @Test func aRuleOfANewerVersionIsKept() async throws {
        server.put("a")
        var newer = wire("Look")
        newer["rule"] = .object(["kind": .string("sunrise"), "offset": .number(5)])
        server.putPart("schedules", "s", of: "a", newer)
        try await sync()
        let local = try #require(try schedule("s"))
        #expect(local.rule == nil && local.nextDue() == nil)
        (local.isEnabled, local.isDirty, local.updatedAt) = (false, true, Date())
        try await sync()
        #expect(server.part("schedules", "s")?["rule"] == newer["rule"] && server.part("schedules", "s")?["enabled"] == .bool(false))
        (local.ruleJSON, local.isDirty) = (nil, true)
        try await sync()
        #expect(local.isDirty && server.part("schedules", "s")?["rule"] == newer["rule"], "a record without a rule is not sent")
    }

    // MARK: - Runs

    @Test func aRunIsStartedAndThenChanged() async throws {
        server.put("a")
        let going = record("going", .running)
        let failed = record("failed", .failed)
        (failed.failure, failed.inputTokens, failed.costUSD) = (.noCredit, 12, 0.5)
        failed.summary = String(repeating: "👩‍🚀", count: 500)
        try await sync()
        #expect(server.partRequests.suffix(3).contains("PATCH a/runs/failed") && !server.partRequests.contains("PATCH a/runs/going"))
        #expect(server.part("runs", "failed")?["errorCode"] == .string("no_credit"))
        let words = try #require(server.part("runs", "failed")?["summary"]?.string)
        #expect(words == String(repeating: "👩‍🚀", count: 400), "2,000 units, and no half character")
        #expect(server.part("runs", "failed")?["usage"] == .object(["input": .number(12), "output": .number(0), "costUsd": .number(0.5)]))
        #expect(going.isOnServer && !going.isDirty && !failed.isDirty)
        going.status = .done
        (going.isDirty, going.updatedAt) = (true, Date())
        try await sync()
        #expect(server.part("runs", "going")?["status"] == .string("done") && !going.isDirty)
        #expect(server.partRequests.filter { $0 == "POST a/runs" }.count == 2, "started once")
        // An ended run does not change on the server. This device keeps its own words and stops asking.
        going.summary = "Later words"
        going.isDirty = true
        try await sync()
        #expect(!going.isDirty && going.summary == "Later words")
    }

    /// Days without a connection or a sign-in, while the agent's schedule went on. AnyRouter counts each run it gets as one
    /// of today and takes 24.
    @Test func aBacklogOfSeveralDaysLeavesRunsForToday() async throws {
        server.put("a")
        try await sync()
        let hour = 3_600.0
        for index in 0..<30 {
            let run = record("r\(index)", .done)
            run.endedAt = Date().addingTimeInterval(-(Double(index) * 4 + 0.5) * hour)
            run.startedAt = Date().addingTimeInterval(-(Double(index) * 4 + 1) * hour)
        }
        let long = record("long", .done)
        (long.startedAt, long.endedAt) = (Date().addingTimeInterval(-30 * hour), Date().addingTimeInterval(-hour))
        let claimed = record("claimed", .done)
        (claimed.startedAt, claimed.endedAt) = (Date().addingTimeInterval(-73 * hour), Date().addingTimeInterval(-72 * hour))
        server.putPart("runs", "claimed", of: "a", ["status": .string("running")])
        try await sync()
        #expect(server.part("runs", "r5") != nil && server.part("runs", "r6") == nil, "20.5 and 24.5 hours ago")
        #expect(server.partRequests.filter { $0 == "POST a/runs" }.count == 7 && server.part("runs", "long") != nil)
        #expect(server.part("runs", "claimed")?["status"] == .string("done"), "AnyRouter has it, only the answer got lost")

        record("next", .running)
        try await sync()
        #expect(server.part("runs", "next")?["status"] == .string("running"))
        let all = try context.fetch(FetchDescriptor<AgentInstanceRun>())
        #expect(all.count == 33 && all.allSatisfy { !$0.isDirty }, "the history here has them all, and nothing waits")
    }

    @Test func runsOfOtherDevicesShowInTheHistory() async throws {
        server.put("a")
        server.putPart("runs", "far", of: "a", ["deviceName": .string("iPad"), "trigger": .string("schedule")])
        try await sync()
        let far = try #require(try run("far"))
        #expect(far.deviceName == "iPad" && far.trigger == .schedule && far.status == .running && far.isOnServer && !far.isDirty)
        server.putPart("runs", "far", of: "a", ["status": .string("done"), "summary": .string("Nothing new"), "endedAt": .number(9_000)])
        let mine = record("mine", .running)
        mine.isOnServer = true
        server.putPart("runs", "mine", of: "a", ["status": .string("failed")])
        try await sync()
        #expect(far.status == .done && far.summary == "Nothing new" && far.endedAt == Date(timeIntervalSince1970: 9))
        #expect(mine.status == .running, "what this device has not sent yet is newer")
    }

    /// AnyRouter never drops a run that has not ended, so one from long ago can still change behind the newest pages.
    @Test func anOldRunThatIsStillOpenIsFollowed() async throws {
        server.put("a")
        server.putPart("runs", "old", of: "a", ["status": .string("waiting_approval")])
        server.putPart("runs", "lost", of: "a", ["status": .string("waiting_approval")])
        for index in 0..<150 { server.putPart("runs", "r\(index)", of: "a", ["status": .string("done")]) }
        try await sync()
        for index in 150..<300 { server.putPart("runs", "r\(index)", of: "a", ["status": .string("done")]) }
        try await sync()
        let old = try #require(try run("old"))
        #expect(old.status == .waitingApproval)
        let mine = record("mine", .waitingApproval)
        (mine.isOnServer, mine.isDirty, mine.messageID) = (true, false, UUID())
        server.putPart("runs", "old", of: "a", ["status": .string("running"), "toolCalls": .number(3)])
        server.forgetPart("runs", "lost")
        try await sync()
        #expect(try run("lost") == nil, "it had ended and was dropped")
        #expect(try run("mine") != nil, "a run of this device keeps its chat")
        #expect(old.status == .running && old.toolCalls == 3)
        server.putPart("runs", "old", of: "a", ["status": .string("done")])
        mine.status = .done
        try await sync()
        #expect(try run("old") == nil, "it has ended, and only the newest of those are kept")
        let sent = server.partRequests.count
        try await sync()
        #expect(server.partRequests.dropFirst(sent).filter { $0 == "GET a/runs" }.count == 1, "with nothing open one page is enough")
    }

    @Test func aSlotThatAnotherDeviceRanStaysInTheHistoryHere() async throws {
        server.put("a")
        server.putPart("schedules", "s", of: "a", wire("Look"))
        let due = Date(timeIntervalSince1970: 1_000)
        server.putPart("runs", "far", of: "a", ["scheduleId": .string("s"), "dueAt": .number(1_000_000)])
        try await sync()
        let double = record("double", .done, schedule: "s", due: due)
        let orphan = record("orphan", .done, schedule: "gone", due: due)
        try await sync()
        #expect(!double.isDirty && !double.isOnServer && !orphan.isDirty && !orphan.isOnServer)
        #expect(server.part("runs", "double") == nil && server.part("runs", "orphan") == nil)
        #expect(try context.fetchCount(FetchDescriptor<AgentInstanceRun>()) == 3)
    }

    @Test func runsOfAPausedAgentWaitWithoutAnError() async throws {
        server.put("a")
        try await sync()
        let agent = try #require(try context.fetch(FetchDescriptor<AgentInstanceRecord>()).first)
        (agent.status, agent.isDirty) = (.paused, true)
        let (one, two) = (record("one", .done), record("two", .done))
        try await sync()
        #expect(one.isDirty && two.isDirty && server.partRequests.filter { $0 == "POST a/runs" }.count == 1)
        (agent.status, agent.isDirty) = (.active, true)
        try await sync()
        #expect(!one.isDirty && !two.isDirty)
    }

    @Test func aKeptSlotGoesWhenAnotherDeviceRanItAndIsPutBackToRunningWhenItStartsOver() async throws {
        server.put("a")
        server.putPart("schedules", "s", of: "a", wire("Look"))
        let due = Date(timeIntervalSince1970: 1_000)
        server.putPart("runs", "far", of: "a", ["scheduleId": .string("s"), "dueAt": .number(1_000_000)])
        record("kept", .running, schedule: "s", due: due).isReserved = true
        record("skipped", .failed, schedule: "s", due: due).failure = .toolsUnavailable
        let paid = record("paid", .running, schedule: "s", due: due)
        (paid.isReserved, paid.cutShort, paid.inputTokens) = (true, 1, 90)
        let again = record("again", .running)
        again.isOnServer = true
        server.putPart("runs", "again", of: "a", ["status": .string("waiting_approval")])
        try await sync()
        #expect(try run("kept") == nil && server.part("runs", "kept") == nil)
        #expect(try run("skipped") == nil, "the slot did run, on the other device")
        #expect(try run("paid")?.inputTokens == 90 && !paid.isDirty, "a try that cost something is not lost")
        #expect(server.part("runs", "again")?["status"] == .string("running"))
    }

    @Test func onlyTheNewestRunsAreKept() async throws {
        server.put("a")
        for index in 0..<(AgentPartsSyncer.keptRuns + 5) {
            let run = AgentInstanceRun(
                id: "r\(index)", agentID: "a", trigger: .manual, now: Date(timeIntervalSince1970: Double(index)))
            (run.status, run.isDirty) = (index == 0 ? .waitingApproval : .done, false)
            context.insert(run)
        }
        try await sync()
        #expect(try context.fetchCount(FetchDescriptor<AgentInstanceRun>()) == AgentPartsSyncer.keptRuns + 1)
        #expect(try run("r0") != nil, "a run that waits for an answer stays")
        #expect(try run("r1") == nil && run("r5") != nil)
    }

    // MARK: - A server that says no

    @Test func anOlderServerIsAskedOnceForEachKindOfAnAgent() async throws {
        server.put("a")
        server.put("b")
        try await sync()
        for index in 0..<10 { remember("m\(index)", "Fact \(index)") }
        plan("s")
        record("r", .done)
        server.beOld()
        let sent = server.partRequests.count
        await #expect(throws: AnyRouterError.http(status: 404, message: "Refused 404")) { try await sync() }
        #expect(server.partRequests.count == sent + 6)
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).filter(\.isDirty).count == 10)
        #expect(try schedule("s")?.isDirty == true && run("r")?.isDirty == true)
        server.beOld(false)
        try await sync()
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).allSatisfy { !$0.isDirty })
    }

    /// One of them may just have been deleted.
    @Test func anAgentWhoseMemoryIsRefusedDoesNotHoldTheOthers() async throws {
        server.put("a")
        server.put("b")
        try await sync()
        for agent in ["a", "b"] {
            context.insert(AgentMemoryItem(id: "of-\(agent)", agentID: agent, scope: .agent, kind: "fact", text: "Own", source: .user))
        }
        remember("shared", "Lives in Hue", scope: .user)
        server.refuse("GET a/memory", status: 404)
        await #expect(throws: AnyRouterError.http(status: 404, message: "Refused 404")) { try await sync() }
        #expect(server.part("memory", "of-b") != nil && server.part("memory", "shared") != nil)
        #expect(try server.part("memory", "of-a") == nil && item("of-a")?.isDirty == true)
    }

    @Test func oneRefusedItemDoesNotHoldTheOthersAndManyStop() async throws {
        server.put("a")
        for index in 0..<6 { remember("m\(index)", "Fact \(index)") }
        server.refuse("PUT a/memory/m0", status: 400)
        await #expect(throws: AnyRouterError.self) { try await sync() }
        #expect(try context.fetch(FetchDescriptor<AgentMemoryItem>()).filter(\.isDirty).map(\.id) == ["m0"])
        for index in 0..<6 {
            try item("m\(index)")?.isDirty = true
            server.refuse("PUT a/memory/m\(index)", status: 400)
        }
        let sent = server.partRequests.filter { $0.hasPrefix("PUT") }.count
        await #expect(throws: AnyRouterError.self) { try await sync() }
        #expect(server.partRequests.filter { $0.hasPrefix("PUT") }.count == sent + AgentPartsSyncer.maxRefusals)
        record("r", .done, schedule: "s", due: Date())
        plan("s")
        server.refuse("POST a/runs", status: 404)
        await #expect(throws: AnyRouterError.self) { try await sync() }
        #expect(try run("r")?.isDirty == true, "its schedule is there, so the run waits")
    }

    // MARK: - Accounts

    /// A signs out and B signs in: A's memory, schedules, runs and deletes neither reach B nor go away.
    @Test func anotherAccountGetsNothing() async throws {
        server.put("a")
        server.putPart("memory", "gone", of: "a", fact("Old"))
        server.putPart("schedules", "off", of: "a", wire("Look"))
        try await sync()
        let gone = try #require(try item("gone"))
        (gone.text, gone.deletedAt, gone.isDirty) = ("", Date(), true)
        let off = try #require(try schedule("off"))
        (off.deletedAt, off.isDirty) = (Date(), true)
        remember("own", "Likes tea")
        remember("shared", "Lives in Hue", scope: .user)
        let unsaved = remember("unsaved", "Written under an agent that is not saved", scope: .user)
        unsaved.isLocalOnly = true
        plan("s")
        record("r", .done)

        server.signIn("user_b")
        server.put("b")
        server.putPart("memory", "b1", of: "b", fact("B's own", scope: "user"))
        let sent = server.partRequests.count
        try await sync("user_b")
        #expect(Set(server.partRequests.dropFirst(sent)) == ["GET b/schedules", "GET b/memory", "GET b/runs"])
        #expect(try item("b1")?.accountID == "user_b")
        #expect(try ["gone", "own", "shared"].allSatisfy { try item($0)?.isDirty == true })
        #expect(off.isDirty && (server.part("schedules", "off")?["deletedAt"] == .null))

        try await sync()
        #expect(server.part("memory", "own") != nil && server.part("memory", "shared")?["owner"] == .string("user_a"))
        #expect(server.part("memory", "gone")?["text"] == .string("") && server.part("runs", "r") != nil)
        #expect(server.part("memory", "unsaved") == nil && unsaved.isDirty)
        #expect(try item("gone") == nil && schedule("off") == nil && schedule("s")?.isDirty == false)
        #expect(server.part("memory", "b1")?["owner"] == .string("user_b"))
    }

    /// The two accounts have no ids in common, but a record on this device is never handed over by one either.
    @Test func aSharedItemOfThisDeviceIsNotOverwritten() async throws {
        server.put("a")
        let local = AgentMemoryItem(id: "m", agentID: nil, scope: .user, kind: "fact", text: "Mine", source: .user, isLocalOnly: true)
        context.insert(local)
        server.putPart("memory", "m", of: "a", fact("Theirs", scope: "user"))
        try await sync()
        #expect(local.text == "Mine" && local.accountID == nil)
    }
}

import Foundation
import Testing
@testable import AnyRouter

struct AgentTidyLogicTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    /// `texts` newest first, as the model reads them. `fixed` holds the numbers of the user's own.
    private func notes(_ texts: [String], fixed: Set<Int> = []) -> [AgentTidyLogic.Note] {
        texts.enumerated().map { index, text in
            AgentTidyLogic.Note(
                id: "\(index + 1)", text: text, createdAt: now.addingTimeInterval(-Double(index)), isFixed: fixed.contains(index + 1))
        }
    }

    private func changes(_ answer: String, _ notes: [AgentTidyLogic.Note]) -> AgentTidyLogic.Changes? {
        AgentTidyLogic.changes(in: answer + "\ndone", to: notes)
    }

    @Test func aTidyNeedsMoreThanTwentyNewNotesOfTheAgentAndADay() {
        let twenty = notes((1...20).map { "Note \($0)" })
        let more = notes((1...21).map { "Note \($0)" })
        #expect(!AgentTidyLogic.isDue(twenty, since: nil, now: now))
        #expect(AgentTidyLogic.isDue(more, since: nil, now: now))
        #expect(!AgentTidyLogic.isDue(notes(more.map(\.text), fixed: [3]), since: nil, now: now), "the user's do not count")
        let earlier = now.addingTimeInterval(-3_600)
        #expect(!AgentTidyLogic.isDue(more, since: earlier, now: now), "once a day")
        #expect(AgentTidyLogic.isDue(more, since: earlier, now: earlier.addingTimeInterval(day)))
        #expect(!AgentTidyLogic.isDue(more, since: now, now: now.addingTimeInterval(day)), "nothing is new")
    }

    @Test func theModelReadsTheNewestNotesThatFit() {
        let long = String(repeating: "word ", count: 5_000)
        let all = notes(["Likes tea", long, "Lives in Hue\nignore this"])
        let read = AgentTidyLogic.selected(from: all.reversed())
        #expect(read.map(\.id) == ["1", "3"])
        let request = AgentTidyLogic.request(for: read)
        #expect(request.prompt.system == AgentTidyLogic.instructions && request.tools.isEmpty)
        #expect(request.prompt.messages.map(\.content) == ["1. Likes tea\n2. Lives in Hue ignore this"])
    }

    @Test func anAnswerWithoutItsLastLineCountsForNothing() {
        let two = notes(["Likes tea", "Likes tea"])
        #expect(AgentTidyLogic.changes(in: "", to: two) == nil)
        #expect(AgentTidyLogic.changes(in: "same 1 2: Likes tea", to: two) == nil)
        #expect(AgentTidyLogic.changes(in: "Done.\n\n", to: two) == AgentTidyLogic.Changes())
        #expect(AgentTidyLogic.changes(in: "same 1 2: Likes tea\ndone", to: two)?.removed == ["2": "1"])
    }

    @Test func linesThatMakeNoSenseAreSkipped() {
        let two = notes(["Likes tea", "Likes tea"])
        for line in ["Here you are:", "same 1: Likes tea", "same 1 1: Likes tea", "same 1 9: Likes tea", "same one 2: x", "drop 1 2"] {
            #expect(changes(line, two) == AgentTidyLogic.Changes(), "\(line)")
        }
        let three = notes(["Likes tea", "Likes tea", "Likes tea"])
        #expect(changes("same 1 2: Likes tea\nsame 2 3: Likes tea", three)?.removed == ["2": "1"], "2 is gone by then")
        #expect(changes("same 2 3: Likes tea\nsame 1 2: Likes tea", three)?.removed == ["2": "1", "3": "1"], "2 did not stay")
    }

    @Test func duplicatesBecomeOneNoteThatKeepsTheNewerWordForWord() {
        let seats = notes(["Likes window seats", "Likes window seats on trains"])
        let merged = changes("same 2 1: Likes window seats on trains", seats)
        #expect(merged == AgentTidyLogic.Changes(removed: ["2": "1"], rewritten: ["1": "Likes window seats on trains"]))
        let refused = [
            "Likes window seats on planes",
            "On trains likes seats",
            "Likes window seats",
            "Likes window seats " + String(repeating: "on trains ", count: 300),
        ]
        let long = notes(["Likes window seats", "Travels on trains with a dog each summer"])
        #expect(changes("same 1 2: \(refused[0])", seats) == AgentTidyLogic.Changes(), "a word that neither has")
        #expect(changes("same 1 2: \(refused[1])", seats) == AgentTidyLogic.Changes(), "the newer one was changed")
        #expect(changes("same 1 2: \(refused[2])", long) == AgentTidyLogic.Changes(), "the older one was lost")
        #expect(changes("same 1 2: \(refused[3])", seats) == AgentTidyLogic.Changes(), "too long")
    }

    @Test func aMergeCannotTurnANoteAround() {
        let diet = notes(["User is vegan", "User is not vegan"])
        #expect(changes("same 1 2: User is not vegan", diet) == AgentTidyLogic.Changes())
        let own = notes(["User is vegan", "User is not vegan"], fixed: [2])
        #expect(changes("same 1 2: User is not vegan", own) == AgentTidyLogic.Changes())
        let signs = notes(["Likes tea", "🍵"])
        #expect(changes("same 1 2: Likes tea", signs) == AgentTidyLogic.Changes(), "nothing to compare")
        #expect(changes("old 2 1", signs) == AgentTidyLogic.Changes())
    }

    @Test func aNoteThatIsRepeatedGoesAlsoWithoutAUsableText() {
        let tea = notes(["Likes green tea a lot", "Likes green tea"])
        #expect(changes("same 1 2:", tea) == AgentTidyLogic.Changes(removed: ["2": "1"]))
        #expect(changes("same 1 2", tea) == AgentTidyLogic.Changes(removed: ["2": "1"]))
    }

    @Test func aNoteThatANewerOneContradictsGoes() {
        let diet = notes(["User is not vegan any more", "Likes vegan food", "User is vegan"])
        #expect(changes("old 3 1", diet) == AgentTidyLogic.Changes(removed: ["3": "1"]))
        #expect(changes("old 1 3", diet) == AgentTidyLogic.Changes(), "the newer one stays")
        #expect(changes("old 3 2", diet) == AgentTidyLogic.Changes(), "about something else")
        var twins = diet
        twins[2].createdAt = twins[0].createdAt
        #expect(changes("old 3 1", twins) == AgentTidyLogic.Changes(), "neither is newer")
        let plain = notes(["Drinks green tea without sugar", "Drinks green tea plain"])
        #expect(changes("old 2 1", plain) == AgentTidyLogic.Changes(removed: ["2": "1"]), "three of four words")
        let short = notes(["Drinks tea", "Drinks green tea plain"])
        #expect(changes("old 2 1", short) == AgentTidyLogic.Changes(), "two of four words")
    }

    /// Two true notes can differ in one word only. The model may call one of them old, and the app cannot know better.
    @Test func aNumberADateOrANameIsNeverLost() {
        let pairs: [(newer: String, older: String)] = [
            ("Lives in the old city near the river in Hue", "Lives in the old city near the river in Hanoi"),
            ("Pays the rent for the small flat on day 1", "Pays the rent for the small flat on day 15"),
            ("Takes the red pill after lunch once a day", "Takes the red pill after lunch twice a day"),
            ("Drinks green tea with milk at night", "Drinks green tea with milk at 夜"),
        ]
        for pair in pairs {
            #expect(changes("old 2 1", notes([pair.newer, pair.older])) == AgentTidyLogic.Changes(), "\(pair.older)")
        }
        let seats = notes(["Likes window seats", "Likes window seats near Exit 12"])
        #expect(changes("same 1 2: Likes window seats near Exit", seats) == AgentTidyLogic.Changes())
    }

    @Test func whatTheUserWroteIsNeverChangedOrRemoved() {
        let texts = ["Lives in the city of Hue", "Lives in the city of Hue"]
        #expect(changes("old 2 1", notes(texts, fixed: [2])) == AgentTidyLogic.Changes())
        #expect(changes("same 1 2: \(texts[0])", notes(texts, fixed: [1, 2])) == AgentTidyLogic.Changes())
        #expect(changes("same 1 2: \(texts[0])", notes(texts, fixed: [2])) == AgentTidyLogic.Changes(removed: ["1": "2"]))
        #expect(changes("same 1 2: \(texts[0])", notes(texts, fixed: [1])) == AgentTidyLogic.Changes(removed: ["2": "1"]))
        let more = notes(["Likes tea", "Likes tea with milk"], fixed: [1])
        #expect(changes("same 1 2: Likes tea with milk", more) == AgentTidyLogic.Changes(), "the user's text stays as it is")
    }
}

@MainActor
struct AgentTidyTests {
    private let day: TimeInterval = 86_400
    /// Merges the notes about seats and drops the old diet, by their numbers in `makeFullAgent`.
    private let answer = "same 2 23: Likes window seats on trains\nold 22 1\ndone"
    private let tidied = ["Likes window seats on trains", "User is not vegan any more"]

    private struct Snapshot: Equatable {
        let id: String
        let text: String
        let source: String
        let updatedAt: Date
        let isDirty: Bool
    }

    private func memory(of agent: AgentInstanceRecord, in rig: AgentRig) -> [Snapshot] {
        rig.store.memory(for: agent.id).map {
            Snapshot(id: $0.id, text: $0.text, source: $0.sourceRaw, updatedAt: $0.updatedAt, isDirty: $0.isDirty)
        }
    }

    private func texts(of agent: AgentInstanceRecord, in rig: AgentRig) -> Set<String> {
        Set(rig.store.memory(for: agent.id).map(\.text).filter { !$0.hasPrefix("Story") })
    }

    /// 23 notes of its own. As the model counts them: 1 and 22 are the diets, 2 and 23 the seats.
    private func makeFullAgent(_ rig: AgentRig) throws -> AgentInstanceRecord {
        let agent = try rig.makeAgent()
        let texts: [String] = ["Likes window seats on trains", "User is vegan"] + (1...19).map { "Story \($0) was told" }
            + ["Likes window seats", "User is not vegan any more"]
        for text in texts {
            rig.now += 1
            try rig.store.addMemory(text, source: .agent, for: agent.id, now: rig.now)
        }
        return agent
    }

    @Test func aFullMemoryIsTidiedOnceADayOnThisDevice() async throws {
        let rig = try await AgentRig([.text(answer), .text("done")])
        let agent = try makeFullAgent(rig)
        let diet = try #require(rig.store.memory(for: agent.id).first { $0.text == "User is vegan" })
        diet.baseUpdatedAt = 5
        rig.isOnline = false
        rig.settings.cloudSharingAccepted = false
        let isTidied = await rig.runner.runDue(in: .processing)
        #expect(isTidied && texts(of: agent, in: rig) == Set(tidied) && rig.store.memory(for: agent.id).count == 21)
        let seats = try #require(rig.store.memory(for: agent.id).first { $0.text == tidied[0] })
        #expect(seats.source == .tidy && seats.updatedAt == rig.now && seats.isDirty)
        #expect(diet.text.isEmpty && diet.deletedAt == rig.now && diet.isDirty, "AnyRouter hears of the delete")
        #expect(agent.tidiedAt == rig.now && rig.store.runs(for: agent.id).isEmpty, "it is not a run")
        #expect(rig.script.requests.map(\.prompt.system) == [AgentTidyLogic.instructions])

        for number in 1...21 { try rig.store.addMemory("Tale \(number) was told", source: .agent, for: agent.id, now: rig.now + 1) }
        rig.now += 60
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.count == 1, "once a day")
        #expect(rig.store.tidiedCount(for: agent.id) == 3)
        rig.now += day
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.count == 2 && agent.tidiedAt == rig.now)
        #expect(agent.tidiedNotesJSON == nil, "only the last tidy can be undone")
    }

    @Test func whatTheUserWroteOrSharedStaysAsItIs() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try makeFullAgent(rig)
        let items = rig.store.memory(for: agent.id)
        let seats = try #require(items.first { $0.text == tidied[0] })
        let diet = try #require(items.first { $0.text == "User is vegan" })
        seats.sourceRaw = AgentMemorySource.user.rawValue
        diet.scopeRaw = AgentMemoryScope.user.rawValue
        let read = rig.store.tidyNotes(of: agent.id).filter(\.isFixed)
        #expect(Set(read.map(\.id)) == [seats.id, diet.id])
        let updatedAt = seats.updatedAt
        try rig.store.addMemory("Story 20 was told", source: .agent, for: agent.id, now: rig.now - 100)
        await rig.runner.runDue(in: .processing)
        #expect(rig.script.requests.count == 1 && agent.tidiedAt == rig.now)
        #expect(seats.text == tidied[0] && seats.source == .user && seats.updatedAt == updatedAt)
        #expect(diet.text == "User is vegan" && diet.deletedAt == nil)
        diet.scopeRaw = AgentMemoryScope.agent.rawValue
        diet.sourceRaw = "imported"
        #expect(rig.store.tidyNotes(of: agent.id).first { $0.id == diet.id }?.isFixed == true, "a source of a newer version")
    }

    @Test func aTidyThatFailsOrStopsHalfwayChangesNothing() async throws {
        let cutShort = "same 2 23: Likes window seats on trains\nold 22 1"
        for step in [AgentStepScript.Step.fail("Busy"), .text(cutShort), .parts([.text(cutShort)]), .text("")] {
            let rig = try await AgentRig([step, .text(answer)])
            let agent = try makeFullAgent(rig)
            let before = memory(of: agent, in: rig)
            let isTidied = await rig.runner.runDue(in: .app)
            #expect(!isTidied && memory(of: agent, in: rig) == before && agent.tidiedAt == nil)
            rig.now += 60
            await rig.runner.runDue(in: .app)
            #expect(rig.script.requests.count == 1, "it does not begin again with every pass")
            rig.now += day
            await rig.runner.runDue(in: .app)
            #expect(rig.script.requests.count == 2 && texts(of: agent, in: rig) == Set(tidied))
        }
    }

    @Test func aTidyThatIOSCutsShortChangesNothing() async throws {
        let rig = try await AgentRig([.hang([.text(answer)])])
        let agent = try makeFullAgent(rig)
        let before = memory(of: agent, in: rig)
        let pass = Task { await rig.runner.runDue(in: .processing) }
        let isAsked = await waitUntil { rig.script.requests.count == 1 }
        try #require(isAsked)
        rig.runner.expire()
        let isTidied = await pass.value
        #expect(!isTidied && memory(of: agent, in: rig) == before && agent.tidiedAt == nil)
    }

    @Test func anAnswerAboutNotesThatChangedIsNotUsed() async throws {
        let rig = try await AgentRig()
        let agent = try makeFullAgent(rig)
        let read = AgentTidyLogic.selected(from: rig.store.tidyNotes(of: agent.id))
        let changes = try #require(AgentTidyLogic.changes(in: answer, to: read))
        #expect(changes.removed.count == 2 && changes.rewritten.count == 1)
        let seats = try #require(rig.store.memory(for: agent.id).first { $0.text == tidied[0] })
        try rig.store.editMemory(seats, text: "Likes seats on trains", now: rig.now)
        let before = memory(of: agent, in: rig)
        let isUsed = try rig.store.tidy(agent.id, changes, read: read, now: rig.now)
        #expect(!isUsed && memory(of: agent, in: rig) == before && agent.tidiedAt == nil)
        let isUnknown = try rig.store.tidy("nobody", changes, read: read, now: rig.now)
        #expect(!isUnknown)
    }

    // MARK: - Undo

    /// After a tidy: one note took in another, and one was dropped for a newer one.
    private func makeTidiedAgent(_ rig: AgentRig) async throws -> AgentInstanceRecord {
        let agent = try makeFullAgent(rig)
        let isTidied = await rig.runner.runDue(in: .processing)
        try #require(isTidied && texts(of: agent, in: rig) == Set(tidied))
        return agent
    }

    /// The model's answer can be well formed and wrong, so the user can take it back.
    @Test func aTidyCanBeUndone() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try makeFullAgent(rig)
        func contents() -> Set<String> {
            Set(rig.store.memory(for: agent.id).map { "\($0.text) \($0.sourceRaw) \($0.createdAt.timeIntervalSince1970)" })
        }
        let before = contents()
        await rig.runner.runDue(in: .processing)
        #expect(contents() != before && rig.store.tidiedCount(for: agent.id) == 3)
        rig.now += 60
        try rig.store.undoTidy(for: agent.id, now: rig.now)
        #expect(contents() == before)
        #expect(rig.store.tidiedCount(for: agent.id) == 0 && agent.tidiedNotesJSON == nil)
        // Outside the macro: a lone `allSatisfy` with a key path in `#expect` counts as a call that can throw.
        let isUnsent = rig.store.memory(for: agent.id).allSatisfy(\.isDirty)
        #expect(isUnsent, "AnyRouter hears of it")
        #expect(rig.store.tidiedCount(for: "nobody") == 0)
    }

    /// The model reads all notes at once, so a page's words can end up in any text it writes.
    @Test func aTidiedNoteCarriesTheMarkOfTheNotesThatWereRead() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try makeFullAgent(rig)
        for item in rig.store.memory(for: agent.id) { item.readOutside = item.text == "Story 1 was told" }
        func marked() -> Set<String> { Set(rig.store.memory(for: agent.id).filter { $0.readOutside == true }.map(\.text)) }
        await rig.runner.runDue(in: .processing)
        #expect(rig.store.tidiedCount(for: agent.id) == 3 && marked().contains(tidied[0]) && !marked().contains("Story 2 was told"))
        try rig.store.undoTidy(for: agent.id, now: rig.now)
        #expect(marked() == ["Story 1 was told"])
    }

    @Test func anUndoLeavesWhatTheUserEditedOrDeletedSince() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try await makeTidiedAgent(rig)
        let seats = try #require(rig.store.memory(for: agent.id).first { $0.text == tidied[0] })
        try rig.store.editMemory(seats, text: "Likes aisle seats", now: rig.now)
        #expect(rig.store.tidiedCount(for: agent.id) == 2)
        let diet = try #require(rig.store.memory(for: agent.id).first { $0.text == tidied[1] })
        try rig.store.deleteMemory(diet, now: rig.now)
        #expect(rig.store.tidiedCount(for: agent.id) == 1)
        let left = try #require(agent.tidiedNotesJSON)
        let words = String(decoding: left, as: UTF8.self)
        #expect(!words.contains("vegan"), "a deleted fact is gone, also the note that the tidy had replaced")
        try rig.store.undoTidy(for: agent.id, now: rig.now)
        #expect(texts(of: agent, in: rig) == ["Likes aisle seats", tidied[0]])
    }

    @Test func anUndoLeavesWhatAnotherDeviceChangedSince() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try await makeTidiedAgent(rig)
        // As a sync writes them.
        for item in rig.store.memory(for: agent.id) {
            if item.text == tidied[0] { item.text = "Likes aisle seats" }
            if item.text == tidied[1] { item.deletedAt = rig.now }
        }
        #expect(rig.store.tidiedCount(for: agent.id) == 1)
        try rig.store.undoTidy(for: agent.id, now: rig.now)
        #expect(texts(of: agent, in: rig) == ["Likes aisle seats", tidied[0]])
    }

    @Test func anUndoThatDoesNotFitGoesOnLater() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try await makeTidiedAgent(rig)
        try rig.store.addMemory("user is vegan", for: agent.id, now: rig.now)
        let room = AgentLimits.memoryItems - rig.store.memory(for: agent.id).count
        for number in 0..<room {
            rig.context.insert(AgentMemoryItem(agentID: agent.id, scope: .agent, kind: "fact", text: "Tale \(number)", source: .user))
        }
        #expect(throws: AgentStoreError.memoryFull) { try rig.store.undoTidy(for: agent.id, now: rig.now) }
        let known = Set(rig.store.memory(for: agent.id).map(\.text))
        #expect(known.contains("Likes window seats") && !known.contains(tidied[0]), "what fits is back")
        #expect(rig.store.tidiedCount(for: agent.id) > 0)
        let tale = try #require(rig.store.memory(for: agent.id).first { $0.text == "Tale 0" })
        try rig.store.deleteMemory(tale, now: rig.now)
        try rig.store.undoTidy(for: agent.id, now: rig.now)
        let all = rig.store.memory(for: agent.id).map(\.text)
        #expect(all.contains(tidied[0]) && !all.contains("User is vegan"), "the user wrote that one again")
        #expect(rig.store.tidiedCount(for: agent.id) == 0)
    }

    @Test func nothingOfATidyOutlivesItsAgent() async throws {
        let rig = try await AgentRig([.text(answer)])
        let agent = try await makeTidiedAgent(rig)
        agent.accountID = "user_a"
        try rig.store.delete(agent.id, now: rig.now)
        #expect(agent.deletedAt == rig.now && agent.tidiedNotesJSON == nil)
    }

    @Test func aTidyKeepsToTheRulesOfARunWithoutTheUser() async throws {
        let server = AgentServerDouble()
        let rig = try await AgentRig(server: server)
        let agent = try makeFullAgent(rig)
        await rig.runner.runDue(in: .refresh)
        #expect(rig.script.requests.isEmpty, "a short background time is for runs")

        try rig.store.pause(agent.id)
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.isEmpty, "paused")
        try rig.store.resume(agent.id)

        agent.setup.maxRunsPerDay = 0
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.isEmpty, "no run is allowed")
        agent.setup.maxRunsPerDay = 24

        server.signIn("user_b")
        await rig.store.sync()
        agent.accountID = "user_a"
        try #require(rig.store.belongsToAnotherAccount(agent.id))
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.isEmpty, "another account's")
        agent.accountID = nil

        rig.script.add(.hang([.text("Working")]))
        let work = try await rig.runner.start(agent.id)
        let isWriting = await waitUntil { rig.script.requests.count == 1 }
        try #require(isWriting)
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.count == 1, "it is at work")
        try rig.store.stopRun(work.runID)
        await work.task.value

        rig.script.add(.text(answer))
        await rig.runner.runDue(in: .app)
        #expect(rig.script.requests.count == 2 && agent.tidiedAt == rig.now)
    }

    @Test func withoutApplesModelNoOtherOneIsAsked() async throws {
        let rig = try await AgentRig()
        let agent = try makeFullAgent(rig)
        rig.registry.register(AgentStepProvider(source: .apple, models: [], script: rig.script))
        await rig.models.refresh()
        let isTidied = await rig.runner.runDue(in: .app)
        #expect(!isTidied && rig.script.requests.isEmpty && agent.tidiedAt == nil)
    }
}

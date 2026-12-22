import Foundation
import Testing
@testable import AnyRouter

struct AgentInstancePlanTests {
    private func listed(_ id: String, _ updatedAt: Int64) -> AgentInstanceSummary {
        AgentInstanceSummary(id: id, name: "Bot", updatedAt: updatedAt)
    }

    private func plan(
        _ remote: [AgentInstanceSummary], complete: Bool = true, _ local: AgentInstanceSync...
    ) -> AgentInstancePlan {
        AgentInstanceMerge.plan(remote: remote, isComplete: complete, local: local)
    }

    @Test func onlyANewerOrUnknownAgentIsReadInFull() {
        let remote = [listed("same", 100), listed("newer", 200), listed("new", 5), listed("new", 5)]
        let result = plan(
            remote, AgentInstanceSync(id: "same", baseUpdatedAt: 100), AgentInstanceSync(id: "newer", baseUpdatedAt: 100))
        #expect(result == AgentInstancePlan(toFetch: ["newer", "new"]))
    }

    @Test func aDirtyAgentWhoseServerCopyMovedOnIsReadToo() {
        let result = plan([listed("a", 200)], AgentInstanceSync(id: "a", baseUpdatedAt: 100, isDirty: true))
        #expect(result.toFetch == ["a"], "the edit merges into the newer copy; neither side is dropped")
    }

    @Test func aMissingAgentIsAskedForAndNeverJustRemoved() {
        #expect(plan([], AgentInstanceSync(id: "a", baseUpdatedAt: 100)) == AgentInstancePlan(toConfirm: ["a"]))
    }

    @Test func halfAListSaysNothingAboutTheRest() {
        let result = plan(
            [], complete: false, AgentInstanceSync(id: "a", baseUpdatedAt: 100),
            AgentInstanceSync(id: "b", baseUpdatedAt: nil, isDirty: true, deletedAt: 5))
        #expect(result == AgentInstancePlan())
    }

    @Test func anAgentTheServerNeverHadStays() {
        let result = plan(
            [], AgentInstanceSync(id: "kept", baseUpdatedAt: nil), AgentInstanceSync(id: "draft", baseUpdatedAt: nil, isDirty: true),
            AgentInstanceSync(id: "edited", baseUpdatedAt: 100, isDirty: true),
            AgentInstanceSync(id: "dropped", baseUpdatedAt: nil, isDirty: true, deletedAt: 5))
        #expect(result == AgentInstancePlan(toPurge: ["dropped"]))
    }

    @Test func anAgentThatIsNotSavedIsLeftAlone() {
        let off = AgentInstanceSync(id: "a", baseUpdatedAt: 100, isOff: true)
        #expect(plan([listed("a", 200)], off) == AgentInstancePlan(), "a kept copy is not read back")
        #expect(plan([], off) == AgentInstancePlan(), "and its absence removes nothing")
    }

    @Test func aDeleteLosesOnlyToAChangeMadeAfterIt() {
        let deleted = AgentInstanceSync(id: "a", baseUpdatedAt: 100, isDirty: true, deletedAt: 200)
        #expect(plan([listed("a", 300)], deleted).toFetch == ["a"])
        #expect(plan([listed("a", 150)], deleted) == AgentInstancePlan())
        // The phone's clock is behind: the server's copy is the one that was deleted, so it does not come back.
        let slow = AgentInstanceSync(id: "a", baseUpdatedAt: 100, isDirty: true, deletedAt: 50)
        #expect(plan([listed("a", 100)], slow) == AgentInstancePlan())
        let unsent = AgentInstanceSync(id: "a", baseUpdatedAt: nil, isDirty: true, deletedAt: 50)
        #expect(plan([listed("a", 100)], unsent) == AgentInstancePlan())
        #expect(plan([], deleted) == AgentInstancePlan())
    }
}

struct AgentInstanceMergeTests {
    private let base = AgentInstanceDTO(
        id: "a", name: "Bot", description: "First", config: ["goal": .string("old"), "version": .number(1)],
        createdAt: 1_000, updatedAt: 2_000)

    private func changed(_ updatedAt: Int64, _ change: (inout AgentInstanceDTO) -> Void) -> AgentInstanceDTO {
        var copy = base
        copy.updatedAt = updatedAt
        change(&copy)
        return copy
    }

    @Test func changesToDifferentFieldsBothSurvive() {
        let local = changed(3_000) {
            $0.config["goal"] = .string("new")
            $0.config["version"] = nil
        }
        let remote = changed(9_000) {
            $0.name = "Renamed"
            $0.config["toolNames"] = .array([.string("web_search")])
        }
        let merged = AgentInstanceDTO.merged(base: base, local: local, remote: remote)
        #expect(merged.name == "Renamed" && merged.description == "First" && merged.updatedAt == 9_000)
        #expect(merged.config == ["goal": .string("new"), "toolNames": .array([.string("web_search")])])
    }

    @Test func theSameFieldChangedTwiceGoesToTheLaterEdit() {
        let local = changed(5_000) { $0.icon = "bolt" }
        let earlier = changed(4_000) { $0.icon = "globe" }
        let later = changed(6_000) { $0.icon = "globe" }
        #expect(AgentInstanceDTO.merged(base: base, local: local, remote: earlier).icon == "bolt")
        #expect(AgentInstanceDTO.merged(base: base, local: local, remote: later).icon == "globe")
    }

    @Test func aRecordHoldsTheWholeDocumentAndKnowsWhatTheServerHad() {
        let original = AgentInstanceDTO(
            id: "a1", name: "Bot", description: "Desc", icon: "bot", modelRef: "anyrouter/auto",
            config: ["temp": .number(0.5)], metadata: ["n": .number(2)], authConfigured: true, authHint: "hint",
            createdAt: 1_700_000_000_000, updatedAt: 1_700_000_001_000)
        let record = AgentInstanceRecord.make(from: original, syncedAt: Date(timeIntervalSince1970: 1_700_000_002))
        #expect(record.makeDTO() == original && record.base == original)
        #expect(!record.isDirty && record.deletedAt == nil)
        #expect(record.lastSyncedAt == Date(timeIntervalSince1970: 1_700_000_002))
    }

    @Test func aCleanRecordTakesTheServersCopy() {
        let record = AgentInstanceRecord.make(from: base)
        record.merge(changed(9_000) { $0.config = [:] })
        #expect(record.config.isEmpty && !record.isDirty && record.updatedAt == AgentInstanceClock.date(fromMillis: 9_000))
    }

    @Test func aDirtyRecordKeepsItsEditAndStaysDirty() {
        let record = AgentInstanceRecord.make(from: base)
        record.config = ["goal": .string("mine"), "version": .number(1)]
        record.isDirty = true
        let edited = Date(timeIntervalSince1970: 1)
        record.updatedAt = edited
        // This phone's clock is behind the server. The edit still survives, because the server's goal did not change.
        record.merge(changed(9_000) { $0.name = "Theirs" })
        #expect(record.name == "Theirs" && record.config["goal"] == .string("mine"))
        #expect(record.isDirty && record.updatedAt == edited && record.base?.updatedAt == 9_000)
    }

    @Test func anEditMadeWhileAPushWasOutIsNotLost() {
        let record = AgentInstanceRecord.make(from: base)
        record.name = "Sent"
        record.isDirty = true
        let sent = record.makeDTO()
        record.name = "Typed while sending"
        record.merge(changed(9_000) { $0.name = "Sent" }, base: sent)
        #expect(record.name == "Typed while sending" && record.isDirty)
        // Nothing changed meanwhile: the answer settles the record.
        record.name = "Sent"
        record.merge(changed(9_500) { $0.name = "Sent" }, base: sent)
        #expect(record.name == "Sent" && !record.isDirty)
    }

    @Test func aRecordTheServerNeverConfirmedKeepsItsOwnValues() {
        let record = AgentInstanceRecord(id: "a", name: "Mine", isDirty: true)
        #expect(record.config.isEmpty && record.metadata.isEmpty && record.base == nil)
        record.merge(base)
        #expect(record.name == "Mine" && record.isDirty)
    }

    @Test func aWaitingDeleteStaysWaitingThroughAMerge() {
        let record = AgentInstanceRecord.make(from: base)
        record.deletedAt = Date(timeIntervalSince1970: 5)
        record.merge(changed(9_000) { $0.name = "Theirs" })
        #expect(record.deletedAt == Date(timeIntervalSince1970: 5))
        record.base = nil
        #expect(record.baseJSON == nil)
    }

    @Test func theClockRoundTrips() {
        let ms: Int64 = 1_700_000_000_123
        #expect(AgentInstanceClock.millis(from: AgentInstanceClock.date(fromMillis: ms)) == ms)
    }
}

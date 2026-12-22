import Foundation
import Testing
@testable import AnyRouter

struct AgentInstanceMergeTests {
    private func dto(id: String, name: String = "Bot", updatedAt: Int64) -> AgentInstanceDTO {
        AgentInstanceDTO(id: id, name: name, updatedAt: updatedAt)
    }

    private func makeSync(
        id: String, updatedAt: Int64, name: String = "Bot", isDirty: Bool = false,
        deletedAt: Int64? = nil, clock: Int64? = nil, lastSyncedAt: Int64? = 1000
    ) -> AgentInstanceSync {
        let document = AgentInstanceDTO(id: id, name: name, updatedAt: updatedAt)
        return AgentInstanceSync(
            id: id, document: document, clock: clock ?? updatedAt, isDirty: isDirty,
            deletedAt: deletedAt, lastSyncedAt: lastSyncedAt)
    }

    @Test func remoteNewerOverwritesACleanLocalRecord() {
        let remote = [dto(id: "a", name: "Remote", updatedAt: 200)]
        let local = [makeSync(id: "a", updatedAt: 100, name: "Local", clock: 100, lastSyncedAt: 100)]

        let plan = AgentInstanceMerge.merge(remote: remote, local: local)

        #expect(plan.toUpsertLocal.map(\.id) == ["a"])
        #expect(plan.toUpsertLocal.first?.name == "Remote")
        #expect(plan.toPushPatch.isEmpty && plan.toPushCreate.isEmpty && plan.toPushDelete.isEmpty)
        #expect(plan.toDeleteLocal.isEmpty)
    }

    @Test func localDirtyNewerIsPreservedAndQueuedForPatch() {
        let remote = [dto(id: "a", name: "Remote", updatedAt: 100)]
        let local = [makeSync(
            id: "a", updatedAt: 100, name: "Local edits", isDirty: true, clock: 200, lastSyncedAt: 100)]

        let plan = AgentInstanceMerge.merge(remote: remote, local: local)

        #expect(plan.toPushPatch.map(\.id) == ["a"])
        #expect(plan.toPushPatch.first?.name == "Local edits")
        #expect(plan.toUpsertLocal.isEmpty, "a newer dirty local record is not overwritten by the pull")
        #expect(plan.toPushCreate.isEmpty && plan.toPushDelete.isEmpty && plan.toDeleteLocal.isEmpty)
    }

    @Test func newerLocalTombstonePushesDeleteAndIsNotResurrected() {
        let remote = [dto(id: "a", name: "Gone", updatedAt: 100)]
        let local = [makeSync(
            id: "a", updatedAt: 100, isDirty: true, deletedAt: 200, clock: 200, lastSyncedAt: 100)]

        let plan = AgentInstanceMerge.merge(remote: remote, local: local)

        #expect(plan.toPushDelete == ["a"])
        #expect(plan.toUpsertLocal.isEmpty && plan.toDeleteLocal.isEmpty, "the tombstone stays until the DELETE succeeds")
    }

    @Test func remoteNewerThanATombstoneWinsAndResurrectsTheRecord() {
        let remote = [dto(id: "a", name: "Remote newer", updatedAt: 300)]
        let local = [makeSync(
            id: "a", updatedAt: 100, isDirty: true, deletedAt: 200, clock: 200, lastSyncedAt: 100)]

        let plan = AgentInstanceMerge.merge(remote: remote, local: local)

        #expect(plan.toUpsertLocal.map(\.id) == ["a"])
        #expect(plan.toPushDelete.isEmpty && plan.toDeleteLocal.isEmpty)
    }

    @Test func aCleanLocalRecordAheadOfTheServerIsKeptAndNotPushed() {
        let remote = [dto(id: "a", name: "Remote", updatedAt: 100)]
        let local = [makeSync(id: "a", updatedAt: 100, name: "Local newer", isDirty: false, clock: 200)]

        let plan = AgentInstanceMerge.merge(remote: remote, local: local)

        #expect(plan.toUpsertLocal.isEmpty && plan.toPushPatch.isEmpty && plan.toPushCreate.isEmpty)
        #expect(plan.toPushDelete.isEmpty && plan.toDeleteLocal.isEmpty)
    }

    @Test func tombstoneAbsentFromTheFullRemoteSetIsPurgedLocally() {
        let local = [makeSync(
            id: "a", updatedAt: 100, isDirty: true, deletedAt: 200, clock: 200, lastSyncedAt: 100)]

        let plan = AgentInstanceMerge.merge(remote: [], local: local)

        #expect(plan.toDeleteLocal == ["a"])
        #expect(plan.toPushDelete.isEmpty, "the server already lacks it; absence reconciles the delete")
    }

    @Test func dirtyLocalAbsentFromRemoteQueuesAnIdempotentCreateWithTheClientUUID() {
        let uuid = "11111111-1111-1111-1111-111111111111"
        let local = [makeSync(
            id: uuid, updatedAt: 0, name: "Offline bot", isDirty: true, clock: 50, lastSyncedAt: nil)]

        let first = AgentInstanceMerge.merge(remote: [], local: local)
        #expect(first.toPushCreate.map(\.id) == [uuid])
        #expect(first.toPushCreate.first?.name == "Offline bot")
        #expect(first.toPushPatch.isEmpty && first.toPushDelete.isEmpty)

        // The same client UUID is the idempotency key for a retried create.
        let second = AgentInstanceMerge.merge(remote: [], local: local)
        #expect(second.toPushCreate.map(\.id) == [uuid])
    }

    @Test func remoteOnlyInsertsAndACleanLocalAbsentFromTheFullSetDeletes() {
        let insert = AgentInstanceMerge.merge(remote: [dto(id: "new", name: "New", updatedAt: 9)], local: [])
        #expect(insert.toUpsertLocal.map(\.id) == ["new"])

        let local = [makeSync(id: "old", updatedAt: 5, clock: 5, lastSyncedAt: 5)]
        let deleted = AgentInstanceMerge.merge(remote: [], local: local)
        #expect(deleted.toDeleteLocal == ["old"])
        #expect(deleted.toUpsertLocal.isEmpty && deleted.toPushDelete.isEmpty)
    }

    @Test func pushActionsSplitsCreatesPatchesAndDeletes() {
        let create = makeSync(id: "c", updatedAt: 0, isDirty: true, clock: 1, lastSyncedAt: nil)
        let patch = makeSync(id: "p", updatedAt: 10, isDirty: true, clock: 20, lastSyncedAt: 10)
        let delete = makeSync(id: "d", updatedAt: 10, isDirty: true, deletedAt: 30, clock: 30, lastSyncedAt: 10)
        let clean = makeSync(id: "clean", updatedAt: 10, clock: 10, lastSyncedAt: 10)

        let actions = AgentInstanceMerge.pushActions(local: [create, patch, delete, clean])

        #expect(actions.toPushCreate.map(\.id) == ["c"])
        #expect(actions.toPushPatch.map(\.id) == ["p"])
        #expect(actions.toPushDelete == ["d"])
        #expect(actions.toUpsertLocal.isEmpty && actions.toDeleteLocal.isEmpty)
    }

    @Test func recordMapsToAndFromTheDTOAndApplyClearsDirtyAndTombstone() throws {
        let original = AgentInstanceDTO(
            id: "a1", name: "Bot", description: "Desc", icon: "bot", modelRef: "anyrouter/auto",
            config: ["temp": .number(0.5)], memory: .array([.object(["k": .string("v")])]),
            metadata: ["n": .number(2)], authConfigured: true, authHint: "hint",
            createdAt: 1700000000000, updatedAt: 1700000001000)

        let record = AgentInstanceRecord.make(from: original, syncedAt: Date(timeIntervalSince1970: 1700000002))
        #expect(record.id == "a1" && record.name == "Bot" && record.detailDescription == "Desc")
        #expect(record.authConfigured == true && record.authHint == "hint")
        #expect(record.isDirty == false && record.deletedAt == nil && record.lastSyncedAt != nil)
        #expect(record.makeDTO() == original)

        record.isDirty = true
        record.deletedAt = Date(timeIntervalSince1970: 1700000005)
        let newer = AgentInstanceDTO(id: "a1", name: "Bot v2", updatedAt: 1700000010000)
        record.apply(newer, syncedAt: Date(timeIntervalSince1970: 1700000011))

        #expect(record.name == "Bot v2" && record.isDirty == false && record.deletedAt == nil)
        #expect(record.updatedAt == Date(timeIntervalSince1970: 1700000010))
        #expect(record.makeDTO().updatedAt == 1700000010000)
    }

    @Test func aFreshRecordDefaultsItsDocumentsAndTheClockRoundTrips() {
        let record = AgentInstanceRecord(id: "x", name: "X")
        #expect(record.config == [:] && record.memory == .array([]) && record.metadata == [:])
        #expect(record.makeDTO().id == "x" && record.makeDTO().name == "X")
        let ms: Int64 = 1_700_000_000_123
        #expect(AgentInstanceClock.millis(from: AgentInstanceClock.date(fromMillis: ms)) == ms)
    }
}

import Foundation
import Observation
import SwiftData

/// The sync-relevant value snapshot of a local `AgentInstanceRecord`. The merge works on these so it stays free of
/// SwiftData and networking and is easy to unit test. Timestamps are integer milliseconds, as on the wire.
struct AgentInstanceSync: Equatable, Sendable, Identifiable {
    var id: String
    /// The local field values. `document.updatedAt` is the last server timestamp for a synced record, 0 for a create
    /// that has not reached the server.
    var document: AgentInstanceDTO
    /// The local last-write clock (the record's `updatedAt`); compared against the remote `updatedAt` for LWW.
    var clock: Int64
    var isDirty: Bool = false
    /// Non-nil while a local delete is waiting to reach the server; the value is the delete time.
    var deletedAt: Int64? = nil
    var lastSyncedAt: Int64? = nil
}

/// What a pull/push decided to do. The local lists are applied to SwiftData; the push lists are sent to AnyRouter.
/// Each instance id lands in at most one list.
struct AgentInstancePlan: Equatable, Sendable {
    /// Remote-wins documents to write into local records (clean, no tombstone).
    var toUpsertLocal: [AgentInstanceDTO] = []
    /// Local record ids to remove without a server call: a remote delete, or a tombstone the server no longer lists.
    var toDeleteLocal: [String] = []
    /// Local creates to POST (client UUID makes them idempotent).
    var toPushCreate: [AgentInstanceDTO] = []
    /// Local updates to PATCH (the whole editable document).
    var toPushPatch: [AgentInstanceDTO] = []
    /// Local tombstones to DELETE on the server.
    var toPushDelete: [String] = []
}

/// Pure last-write-wins reconciliation between the cursor pages of `GET /agent/instances` and the local records.
/// No networking, no SwiftData: the store maps records to `AgentInstanceSync` and applies the result.
enum AgentInstanceMerge {
    /// Merges the COMPLETE remote set (every cursor page) against all local sync states. The full set matters for
    /// remote deletes: a clean local id absent from it was deleted on another device. LWW compares the record and
    /// tombstone clocks against the remote `updatedAt`; no separate "now" is needed.
    static func merge(remote: [AgentInstanceDTO], local: [AgentInstanceSync]) -> AgentInstancePlan {
        var plan = AgentInstancePlan()
        let remoteByID = Dictionary(
            remote.filter { !$0.id.isEmpty }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for id in Set(remoteByID.keys).union(localByID.keys) {
            let remoteDTO = remoteByID[id]
            let state = localByID[id]

            // Local tombstone: a pending delete.
            if let state, let deletedAt = state.deletedAt {
                if let remoteDTO {
                    if deletedAt >= remoteDTO.updatedAt {
                        // The local delete is newer and the server still lists the instance: push the DELETE and keep
                        // the tombstone until it succeeds. Do not resurrect the row from the remote copy.
                        plan.toPushDelete.append(id)
                    } else {
                        // The remote was updated after the delete (recreated/undeleted on another device): remote wins.
                        plan.toUpsertLocal.append(remoteDTO)
                    }
                } else {
                    // The server no longer lists it: the deletion has reconciled (or there was never a server copy).
                    // Purge the local tombstone without another call.
                    plan.toDeleteLocal.append(id)
                }
                continue
            }

            if let remoteDTO, let state {
                // Both sides, not tombstoned.
                if state.isDirty && state.clock > remoteDTO.updatedAt {
                    // Unpushed local edit is newer: preserve it and push the whole document. The pull does not overwrite.
                    plan.toPushPatch.append(state.document)
                } else if remoteDTO.updatedAt >= state.clock {
                    // Remote is newer or equal. For a clean record this is the normal remote update; for a dirty local
                    // edit whose clock is behind the server, strict LWW lets the remote supersede it and clears dirty.
                    plan.toUpsertLocal.append(remoteDTO)
                }
                // else: a clean local record somehow ahead of the server; keep it, nothing to push.
                continue
            }

            if let remoteDTO {
                // Remote only: an instance from another device the local store has never seen.
                plan.toUpsertLocal.append(remoteDTO)
                continue
            }

            // Local only.
            guard let state else { continue }
            if state.isDirty {
                // A dirty create/update the full remote set does not list. POST with the client UUID is idempotent:
                // it creates the missing instance or retries an earlier create without a duplicate.
                plan.toPushCreate.append(state.document)
            } else {
                // Clean local record absent from the full remote set: deleted on another device.
                plan.toDeleteLocal.append(id)
            }
        }

        return plan
    }

    /// Local-only pending pushes (no fresh remote page): tombstones DELETE, never-synced dirty records POST, the rest
    /// PATCH. Used by `pushPending()` after local edits; `merge(remote:local:)` is the pull path and is smarter about
    /// remote deletes and conflicts.
    static func pushActions(local: [AgentInstanceSync]) -> AgentInstancePlan {
        var plan = AgentInstancePlan()
        for state in local {
            if state.deletedAt != nil {
                plan.toPushDelete.append(state.id)
            } else if state.isDirty {
                if state.lastSyncedAt == nil || state.document.updatedAt == 0 {
                    plan.toPushCreate.append(state.document)
                } else {
                    plan.toPushPatch.append(state.document)
                }
            }
        }
        return plan
    }
}

/// Thin SwiftData + client wrapper around `AgentInstanceMerge`. Not wired into the UI yet; a later macOS-verified step
/// attaches it to the app's model container and an Agents screen. Most behavior lives in the pure merge enum.
@MainActor @Observable
final class AgentInstanceStore {
    private(set) var instances: [AgentInstanceDTO] = []
    private(set) var isLoading = false
    private(set) var lastError: String?

    private let client: AgentInstancesClient
    private let tokens: any TokenStoring
    private var context: ModelContext?
    private let pageSize: Int

    init(
        client: AgentInstancesClient, tokens: any TokenStoring,
        context: ModelContext? = nil, pageSize: Int = AgentInstancesClient.pageSize
    ) {
        self.client = client
        self.tokens = tokens
        self.context = context
        self.pageSize = pageSize
    }

    func attach(_ context: ModelContext) { self.context = context }

    /// Pulls every cursor page, merges LWW, applies remote wins and remote deletes, then pushes local changes.
    func pull() async {
        guard tokens.token() != nil else {
            lastError = AnyRouterError.signedOut.errorDescription
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let remote = try await fetchAllPages()
            let local = loadSyncStates()
            let plan = AgentInstanceMerge.merge(remote: remote, local: local)
            applyLocal(plan)
            try await execute(plan)
            try? context?.save()
            instances = loadDTOs()
            lastError = nil
        } catch {
            lastError = Self.errorText(error)
        }
    }

    /// Pushes local creates/updates/deletes without a fresh pull. Called after local edits and at the end of a pull.
    func pushPending() async {
        guard tokens.token() != nil else {
            lastError = AnyRouterError.signedOut.errorDescription
            return
        }
        do {
            let actions = AgentInstanceMerge.pushActions(local: loadSyncStates())
            try await execute(actions)
            try? context?.save()
            instances = loadDTOs()
            lastError = nil
        } catch {
            lastError = Self.errorText(error)
        }
    }

    /// Stores the write-only credential for an agent and records the non-secret hint locally.
    /// The secret is never stored on the record; a later pull brings the server's state.
    func putAuth(id: String, secret: String, hint: String? = nil) async {
        guard tokens.token() != nil else {
            lastError = AnyRouterError.signedOut.errorDescription
            return
        }
        do {
            try await client.putAuth(id: id, secret: secret, hint: hint, tokens: tokens)
            if let record = allRecords().first(where: { $0.id == id }) {
                record.authConfigured = true
                record.authHint = hint
                record.lastSyncedAt = Date()
            }
            try? context?.save()
            instances = loadDTOs()
            lastError = nil
        } catch {
            lastError = Self.errorText(error)
        }
    }

    private static func errorText(_ error: any Error) -> String {
        if error is AgentInstancesClient.SessionNeeded { return AgentInstancesClient.sessionNeededText }
        return error.localizedDescription
    }

    // MARK: - Private

    private func fetchAllPages() async throws -> [AgentInstanceDTO] {
        var all: [AgentInstanceDTO] = []
        var cursor: String?
        for _ in 0..<AgentInstancesClient.maxPages {
            let page = try await client.list(limit: pageSize, cursor: cursor, tokens: tokens)
            all.append(contentsOf: page.items)
            cursor = page.nextCursor
            if cursor == nil { break }
        }
        return all
    }

    private func allRecords() -> [AgentInstanceRecord] {
        guard let context else { return [] }
        return (try? context.fetch(FetchDescriptor<AgentInstanceRecord>())) ?? []
    }

    private func loadSyncStates() -> [AgentInstanceSync] {
        allRecords().map { record in
            AgentInstanceSync(
                id: record.id,
                document: record.makeDTO(),
                clock: AgentInstanceClock.millis(from: record.updatedAt),
                isDirty: record.isDirty,
                deletedAt: record.deletedAt.map { AgentInstanceClock.millis(from: $0) },
                lastSyncedAt: record.lastSyncedAt.map { AgentInstanceClock.millis(from: $0) })
        }
    }

    private func loadDTOs() -> [AgentInstanceDTO] {
        allRecords().filter { $0.deletedAt == nil }.map { $0.makeDTO() }
    }

    private func applyLocal(_ plan: AgentInstancePlan) {
        guard let context else { return }
        var byID = Dictionary(allRecords().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let syncedAt = Date()

        for dto in plan.toUpsertLocal {
            if let record = byID[dto.id] {
                record.apply(dto, syncedAt: syncedAt)
            } else {
                let record = AgentInstanceRecord.make(from: dto, syncedAt: syncedAt)
                context.insert(record)
                byID[dto.id] = record
            }
        }
        for id in plan.toDeleteLocal {
            if let record = byID.removeValue(forKey: id) {
                context.delete(record)
            }
        }
        try? context.save()
    }

    /// Sends the push lists and settles the records: a successful create/update applies the server document (clearing
    /// dirty and the tombstone), and a successful delete purges the tombstone.
    private func execute(_ plan: AgentInstancePlan) async throws {
        for dto in plan.toPushCreate {
            let saved = try await client.create(dto, tokens: tokens)
            markPushed(id: dto.id, response: saved)
        }
        for dto in plan.toPushPatch {
            let saved = try await client.update(id: dto.id, patch: dto, tokens: tokens)
            markPushed(id: dto.id, response: saved)
        }
        for id in plan.toPushDelete {
            try await client.delete(id: id, tokens: tokens)
            markDeleted(id: id)
        }
        try? context?.save()
    }

    private func markPushed(id: String, response: AgentInstanceDTO) {
        guard let record = allRecords().first(where: { $0.id == id }) else { return }
        record.apply(response, syncedAt: Date())
    }

    private func markDeleted(id: String) {
        guard let record = allRecords().first(where: { $0.id == id }) else { return }
        context?.delete(record)
    }
}

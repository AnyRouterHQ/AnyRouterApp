import Foundation
import Observation
import SwiftData

/// What a sync needs to know about one local `AgentInstanceRecord`, without SwiftData.
struct AgentInstanceSync: Equatable, Sendable, Identifiable {
    var id: String
    /// `updatedAt` of the server's document this record last held. Nil until the agent has reached the server.
    var baseUpdatedAt: Int64?
    var isDirty = false
    /// Non-nil while a local delete is waiting to reach the server; the value is the delete time.
    var deletedAt: Int64? = nil
}

/// What a listing says to do before the local changes are pushed.
struct AgentInstancePlan: Equatable, Sendable {
    /// Read in full, then merge into the local record.
    var toFetch: [String] = []
    /// Not in the listing. The list is ordered by time and moves while it is paged, so a missing agent is asked for by
    /// id, and only a 404 removes it from the device.
    var toConfirm: [String] = []
    /// Deleted here before the server ever had it: nothing to ask.
    var toPurge: [String] = []
}

/// Compares the summaries of `GET /agent/instances` with the local records. No networking, no SwiftData. Whether the
/// server's copy moved on is judged by the server's clock alone, so a phone with a wrong clock loses nothing.
enum AgentInstanceMerge {
    /// `isComplete` is false when the paging stopped before the last page. An agent missing from half a list says nothing.
    static func plan(remote: [AgentInstanceSummary], isComplete: Bool, local: [AgentInstanceSync]) -> AgentInstancePlan {
        var plan = AgentInstancePlan()
        let states = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var listed: Set<String> = []
        for summary in remote where listed.insert(summary.id).inserted {
            guard let state = states[summary.id] else {
                plan.toFetch.append(summary.id)
                continue
            }
            let movedOn = summary.updatedAt > (state.baseUpdatedAt ?? 0)
            if let deletedAt = state.deletedAt {
                // Changed on another device after it was deleted here: the change wins. Otherwise the delete goes out.
                if state.baseUpdatedAt != nil, movedOn, summary.updatedAt > deletedAt { plan.toFetch.append(summary.id) }
            } else if movedOn {
                plan.toFetch.append(summary.id)
            }
        }
        for state in local where isComplete && !listed.contains(state.id) {
            if state.baseUpdatedAt == nil {
                if state.deletedAt != nil { plan.toPurge.append(state.id) }
            } else if !state.isDirty, state.deletedAt == nil {
                plan.toConfirm.append(state.id)
            }
        }
        return plan
    }
}

/// Thin SwiftData + client wrapper around `AgentInstanceMerge`. Not wired into the UI yet.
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

    /// Reads what changed on AnyRouter, merges it in, then pushes what changed here.
    func sync() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            try await exchange()
            lastError = nil
        } catch {
            lastError = Self.errorText(error)
        }
        do { try context?.save() } catch { lastError = Self.errorText(error) }
        instances = records().filter { $0.deletedAt == nil }.map { $0.makeDTO() }
    }

    /// An answer that refuses one agent does not stop the others; the last refusal is thrown at the end. No network or no
    /// session stops the exchange. What was not sent stays waiting on the device.
    private func exchange() async throws {
        guard tokens.token() != nil else { throw AnyRouterError.signedOut }
        var refusal: AnyRouterError?
        let listing = try await list()
        let plan = AgentInstanceMerge.plan(remote: listing.items, isComplete: listing.isComplete, local: states())
        for record in records() where plan.toPurge.contains(record.id) { context?.delete(record) }
        var unread: Set<String> = []
        for id in plan.toFetch + plan.toConfirm {
            do {
                try await fetch(id)
            } catch let error as AnyRouterError {
                unread.insert(id)
                refusal = error
            }
        }
        // An agent whose newer copy could not be read is not pushed: the push would replace what was not seen.
        let waiting = records().filter { $0.isDirty || $0.deletedAt != nil }.map(\.id)
        for id in waiting where !unread.contains(id) {
            do {
                try await push(id)
            } catch let error as AnyRouterError {
                refusal = error
            }
        }
        if let refusal { throw refusal }
    }

    /// Stores the write-only credential for an agent and records the non-secret hint locally.
    /// The secret is never stored on the record; a later sync brings the server's state.
    func putAuth(id: String, secret: String, hint: String? = nil) async {
        do {
            try await client.putAuth(id: id, secret: secret, hint: hint, tokens: tokens)
            if let record = stored(id) {
                record.authConfigured = true
                record.authHint = hint
            }
            try context?.save()
            instances = records().filter { $0.deletedAt == nil }.map { $0.makeDTO() }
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

    private func list() async throws -> (items: [AgentInstanceSummary], isComplete: Bool) {
        var all: [AgentInstanceSummary] = []
        var cursor: String?
        for _ in 0..<AgentInstancesClient.maxPages {
            let page = try await client.list(limit: pageSize, cursor: cursor, tokens: tokens)
            all.append(contentsOf: page.items)
            cursor = page.nextCursor
            if cursor == nil { return (all, true) }
        }
        return (all, false)
    }

    private func records() -> [AgentInstanceRecord] {
        guard let context else { return [] }
        return (try? context.fetch(FetchDescriptor<AgentInstanceRecord>())) ?? []
    }

    private func stored(_ id: String) -> AgentInstanceRecord? { records().first { $0.id == id } }

    private func states() -> [AgentInstanceSync] {
        records().map { record in
            AgentInstanceSync(
                id: record.id, baseUpdatedAt: record.base?.updatedAt, isDirty: record.isDirty,
                deletedAt: record.deletedAt.map { AgentInstanceClock.millis(from: $0) })
        }
    }

    /// Reads one agent in full and merges it. The record is looked up after the answer, so an edit or a delete made
    /// while the request was out counts.
    private func fetch(_ id: String) async throws {
        do {
            let remote = try await client.get(id: id, tokens: tokens)
            guard let record = stored(id) else {
                context?.insert(AgentInstanceRecord.make(from: remote))
                return
            }
            if let deletedAt = record.deletedAt {
                guard remote.updatedAt > AgentInstanceClock.millis(from: deletedAt) else { return }
                record.deletedAt = nil
            }
            record.merge(remote)
        } catch AnyRouterError.http(status: 404, message: _) {
            // Deleted on another device. An edit made here since then keeps the agent, and the next push creates it again.
            guard let record = stored(id) else { return }
            if record.isDirty { record.base = nil } else { context?.delete(record) }
        }
    }

    /// Sends one agent's waiting change. Every answer merges against what was sent, so an edit made while the request was
    /// out stays and stays dirty. The record is looked up again after each answer: it may be gone.
    private func push(_ id: String) async throws {
        guard let waiting = stored(id) else { return }
        if waiting.deletedAt != nil {
            do {
                try await client.delete(id: id, tokens: tokens)
            } catch AnyRouterError.http(status: 404, message: _) {
                // Already gone on the server.
            }
            if let record = stored(id) { context?.delete(record) }
            return
        }
        if waiting.base == nil {
            let sent = waiting.makeDTO()
            let saved = try await client.create(sent, tokens: tokens)
            // A retried create answers with the row the first try made. It may lack edits made since, so they stay dirty.
            stored(id)?.merge(saved, base: saved.hasSameContent(as: sent) ? sent : saved)
        }
        guard let changed = stored(id), changed.isDirty, changed.deletedAt == nil else { return }
        let sent = changed.makeDTO()
        do {
            let saved = try await client.update(id: id, patch: sent, tokens: tokens)
            stored(id)?.merge(saved, base: sent)
        } catch AnyRouterError.http(status: 404, message: _) {
            // Deleted on another device while it was edited here. The edit keeps the agent: the next sync creates it again.
            stored(id)?.base = nil
        }
    }
}

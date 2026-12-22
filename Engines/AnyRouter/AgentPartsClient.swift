import Foundation

/// One page of an agent's memory, runs or schedules. `items` must be there: an answer without it says nothing about what
/// the server has.
struct AgentPartPage<Item: Decodable & Sendable>: Decodable, Sendable {
    var items: [Item]
    var nextCursor: String?
}

/// Times are integer milliseconds since 1970. The words (`scope`, `source`, `status`, …) stay text, so one this version does
/// not know still decodes.
struct AgentMemoryDTO: Decodable, Equatable, Sendable {
    var id: String
    var scope: String
    var kind: String
    var text: String
    var source: String
    var createdAt: Int64
    var updatedAt: Int64
    /// Non-nil for an item that was deleted. Its `kind` and `text` are empty.
    var deletedAt: Int64?
}

struct AgentMemoryBody: Encodable, Equatable, Sendable {
    var scope: String
    var kind: String
    var text: String
    var source: String
}

struct AgentScheduleDTO: Decodable, Equatable, Sendable {
    var id: String
    var title: String
    var prompt: String
    /// Untyped, so a kind of rule this version does not know is kept and sent back.
    var rule: JSONValue
    var timezone: String
    var enabled: Bool
    var lastRunAt: Int64?
    var createdAt: Int64
    var updatedAt: Int64
    /// Non-nil for a schedule that was deleted. Nothing of it is left in the other fields.
    var deletedAt: Int64?
}

struct AgentScheduleBody: Encodable, Equatable, Sendable {
    var title: String
    var prompt: String
    var rule: JSONValue
    var timezone: String
    var enabled: Bool
    /// Nil keeps the stored value.
    var lastRunAt: Int64?
}

struct AgentRunUsage: Codable, Equatable, Sendable {
    var input: Int
    var output: Int
    /// Nil when nothing was billed or the cost is not known.
    var costUsd: Double?
}

struct AgentRunDTO: Decodable, Equatable, Sendable {
    var id: String
    var trigger: String
    var scheduleId: String?
    var dueAt: Int64?
    var status: String
    var modelRef: String?
    var deviceId: String?
    var deviceName: String?
    var summary: String?
    var errorCode: String?
    var usage: AgentRunUsage
    var toolCalls: Int
    var startedAt: Int64
    var updatedAt: Int64
    var endedAt: Int64?
}

struct AgentRunStart: Encodable, Equatable, Sendable {
    var id: String
    var trigger: String
    /// `scheduleId` and `dueAt` go together: they are the claim to one slot.
    var scheduleId: String?
    var dueAt: Int64?
    var modelRef: String?
    var deviceId: String?
    var deviceName: String?
}

/// What changed in a run. The prompt, the tool arguments and the tool results are never part of it.
struct AgentRunChange: Encodable, Equatable, Sendable {
    var status: String
    var summary: String?
    var errorCode: String?
    var usage: AgentRunUsage
    var toolCalls: Int
}

/// `/agent/instances/:id/{memory,schedules,runs}`.
extension AgentInstancesClient {
    // MARK: - Memory

    /// Items of the agent and the shared ones that changed after `since`, deleted ones included, oldest change first. The
    /// server looks back a minute more, so recent items come again. Without `since`: every item there is, and no deleted one.
    func memory(of agent: String, since: Int64?, cursor: String?, tokens: any TokenStoring) async throws -> AgentPartPage<AgentMemoryDTO> {
        let from = since.map { [URLQueryItem(name: "since", value: String($0))] } ?? []
        return try await part("GET", agent, ["memory"], query: page(cursor) + from, tokens: tokens)
    }

    func putMemory(_ id: String, _ item: AgentMemoryBody, of agent: String, tokens: any TokenStoring) async throws -> AgentMemoryDTO {
        try await part("PUT", agent, ["memory", id], body: item, tokens: tokens)
    }

    func deleteMemory(_ id: String, of agent: String, tokens: any TokenStoring) async throws {
        _ = try await answer("DELETE", agent, ["memory", id], tokens: tokens)
    }

    // MARK: - Schedules

    /// Every schedule of the agent, and the newest deleted ones, in one page.
    func schedules(of agent: String, tokens: any TokenStoring) async throws -> AgentPartPage<AgentScheduleDTO> {
        try await part("GET", agent, ["schedules"], tokens: tokens)
    }

    func putSchedule(
        _ id: String, _ schedule: AgentScheduleBody, of agent: String, tokens: any TokenStoring
    ) async throws -> AgentScheduleDTO {
        try await part("PUT", agent, ["schedules", id], body: schedule, tokens: tokens)
    }

    func deleteSchedule(_ id: String, of agent: String, tokens: any TokenStoring) async throws {
        _ = try await answer("DELETE", agent, ["schedules", id], tokens: tokens)
    }

    // MARK: - Runs

    /// Newest first.
    func runs(of agent: String, cursor: String?, tokens: any TokenStoring) async throws -> AgentPartPage<AgentRunDTO> {
        try await part("GET", agent, ["runs"], query: page(cursor), tokens: tokens)
    }

    /// Starts a run. A retry with the same id returns the stored run. A slot another device has is refused with
    /// `runClaimed`, and then the run must not go on.
    func startRun(_ run: AgentRunStart, of agent: String, tokens: any TokenStoring) async throws -> AgentRunDTO {
        try await part("POST", agent, ["runs"], body: run, tokens: tokens)
    }

    func changeRun(_ id: String, _ change: AgentRunChange, of agent: String, tokens: any TokenStoring) async throws -> AgentRunDTO {
        try await part("PATCH", agent, ["runs", id], body: change, tokens: tokens)
    }

    // MARK: - Helpers

    private func page(_ cursor: String?) -> [URLQueryItem] {
        let limit = URLQueryItem(name: "limit", value: String(Self.pageSize))
        return cursor.map { [limit, URLQueryItem(name: "cursor", value: $0)] } ?? [limit]
    }

    private func part<Answer: Decodable>(
        _ method: String, _ agent: String, _ path: [String], query: [URLQueryItem] = [], body: (any Encodable)? = nil,
        tokens: any TokenStoring
    ) async throws -> Answer {
        let data = try await answer(method, agent, path, query: query, body: body, tokens: tokens)
        do {
            return try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw AnyRouterError.badResponse
        }
    }

    private func answer(
        _ method: String, _ agent: String, _ path: [String], query: [URLQueryItem] = [], body: (any Encodable)? = nil,
        tokens: any TokenStoring
    ) async throws -> Data {
        var url = path.reduce(collectionURL.appending(path: agent)) { $0.appending(path: $1) }
        if !query.isEmpty { url.append(queryItems: query) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try body.map { try encoder.encode($0) }
        return try await send(try await makeRequest(url: url, method: method, tokens: tokens, body: data))
    }
}

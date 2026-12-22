import Foundation

/// `GET /instances`: one cursor page of the signed-in user's agents, as summaries.
struct AgentInstancePage: Equatable, Sendable {
    var items: [AgentInstanceSummary]
    var nextCursor: String?
}

/// The per-user persistent agent instances API (`/api/v1/agent/instances`).
///
/// Every `/api/v1/agent/*` route uses `requireSessionUser`: it accepts a Clerk session JWT and
/// refuses `ak_` and `sk-ar` keys, so the Bearer comes from `sessionToken` (as `AccountClient`
/// does for `/me`), never from the Keychain device key. `tokens` is only the signed-in guard.
/// The auth secret is write-only: `putAuth` sends it in one request body and never stores or logs
/// it, and the DTO has no field for it. A 401, or a session that cannot be read, throws
/// `SessionNeeded`; this never clears the key or signs the user out.
struct AgentInstancesClient: Sendable {
    /// No Clerk session stands behind the device key, or the server refused the one sent.
    struct SessionNeeded: LocalizedError, Equatable {
        var errorDescription: String? { AgentInstancesClient.sessionNeededText }
    }

    /// Someone else signed in while a sync was going. Nothing more is sent for the account it started with.
    struct AccountChanged: LocalizedError, Equatable {
        var errorDescription: String? { "The signed-in account changed. Agents sync again shortly." }
    }

    var config: AnyRouterConfig = .standard
    var session: URLSession = .shared
    /// A fresh Clerk session token for the Bearer header.
    var sessionToken: @Sendable () async throws -> String
    /// The account every request must be for. Each request carries a fresh token, and one of another account is not sent.
    var account: String?

    static let pageSize = 100
    /// Stops a cursor that never ends, as `ArtifactsClient.maxPages` does.
    static let maxPages = 10
    static let sessionNeededText = "Sign out, then sign in again to sync your agents."

    var collectionURL: URL {
        // Append component by component, as ArtifactsClient does, so the base path `/api/v1` is preserved.
        config.baseURL.appending(path: "agent").appending(path: "instances")
    }

    // MARK: - Account

    /// The id of the signed-in account.
    func accountID() async throws -> String {
        guard let id = Self.accountID(of: try await freshToken()) else { throw SessionNeeded() }
        return id
    }

    func acting(as account: String) -> AgentInstancesClient {
        var copy = self
        copy.account = account
        return copy
    }

    /// The `sub` claim of a session token. The token is not verified: the id only tells one account from another here, and
    /// the server checks the token itself.
    static func accountID(of token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text) else { return nil }
        return try? JSONDecoder().decode(Claims.self, from: data).sub
    }

    private struct Claims: Decodable { var sub: String }

    private func freshToken() async throws -> String {
        do {
            return try await sessionToken()
        } catch is ClerkSignInFailure {
            throw SessionNeeded()
        }
    }

    // MARK: - Read

    func list(limit: Int? = nil, cursor: String? = nil, tokens: any TokenStoring) async throws -> AgentInstancePage {
        var query = [URLQueryItem(name: "limit", value: String(limit ?? Self.pageSize))]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        let request = try await makeRequest(
            url: collectionURL.appending(queryItems: query), method: "GET", tokens: tokens, timeout: 20)
        return try Self.decodePage(try await send(request))
    }

    func get(id: String, tokens: any TokenStoring) async throws -> AgentInstanceDTO {
        let request = try await makeRequest(
            url: collectionURL.appending(path: id), method: "GET", tokens: tokens, timeout: 20)
        return try Self.decodeInstance(try await send(request))
    }

    // MARK: - Write

    /// `POST /instances`. Supplying the client's UUID makes the create idempotent: a retried POST does not duplicate.
    func create(_ instance: AgentInstanceDTO, tokens: any TokenStoring) async throws -> AgentInstanceDTO {
        let body = try Self.createBody(instance)
        let request = try await makeRequest(
            url: collectionURL, method: "POST", tokens: tokens, body: body)
        return try Self.decodeInstance(try await send(request))
    }

    /// `PATCH /instances/:id`. The sync layer always has the whole local document, so this sends the editable
    /// fields; `config` and `metadata` replace the server's, and omitted optionals are sent as null to clear them.
    /// `baseUpdatedAt` is the version the edit was made on: a row that moved on answers `AgentRefused.agentConflict`.
    func update(
        id: String, patch instance: AgentInstanceDTO, baseUpdatedAt: Int64? = nil, tokens: any TokenStoring
    ) async throws -> AgentInstanceDTO {
        let body = try Self.patchBody(instance, baseUpdatedAt: baseUpdatedAt)
        let request = try await makeRequest(
            url: collectionURL.appending(path: id), method: "PATCH", tokens: tokens, body: body)
        return try Self.decodeInstance(try await send(request))
    }

    /// `DELETE /instances/:id`. 204 or an empty 200 is success; the body is not parsed.
    func delete(id: String, tokens: any TokenStoring) async throws {
        let request = try await makeRequest(
            url: collectionURL.appending(path: id), method: "DELETE", tokens: tokens, timeout: 30)
        _ = try await send(request)
    }

    /// `PUT /instances/:id/auth` with the write-only secret. The secret lives only in this request body; it is
    /// never put on the DTO, the record, or the logs. The answer reports whether auth is configured and a
    /// non-secret hint.
    func putAuth(id: String, secret: String, hint: String? = nil, tokens: any TokenStoring) async throws {
        var body: [String: Any] = ["secret": secret]
        if let hint { body["hint"] = hint }
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        let request = try await makeRequest(
            url: collectionURL.appending(path: id).appending(path: "auth"), method: "PUT",
            tokens: tokens, body: data)
        _ = try await send(request)
    }

    // MARK: - Helpers

    func makeRequest(
        url: URL, method: String, tokens: any TokenStoring, body: Data? = nil, timeout: TimeInterval = 30
    ) async throws -> URLRequest {
        guard tokens.token() != nil else { throw AnyRouterError.signedOut }
        let bearer = try await freshToken()
        if let account, Self.accountID(of: bearer) != account { throw AccountChanged() }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        config.applyHeaders(&request, key: bearer)
        request.httpBody = body
        return request
    }

    func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = AnyRouterError.status(of: response)
        if status == 401 { throw SessionNeeded() }
        if let refusal = AgentRefused.read(data, status: status) { throw refusal }
        if status == 429 {
            throw AgentRateLimited(retryAfter: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After"))
        }
        guard (200..<300).contains(status) else {
            throw AnyRouterError.http(
                status: status, message: AnyRouterError.message(from: data, status: status))
        }
        return data
    }

    static func createBody(_ dto: AgentInstanceDTO) throws -> Data {
        var body = editableBody(dto)
        body["id"] = dto.id
        // A new agent is active unless the body says otherwise.
        if dto.status == .active { body["status"] = nil }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    static func patchBody(_ dto: AgentInstanceDTO, baseUpdatedAt: Int64? = nil) throws -> Data {
        var body = editableBody(dto)
        if let baseUpdatedAt { body["baseUpdatedAt"] = baseUpdatedAt }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func editableBody(_ dto: AgentInstanceDTO) -> [String: Any] {
        var body: [String: Any] = [
            "name": dto.name,
            "status": dto.status.rawValue,
            "config": dto.config.mapValues { jsonValue($0) },
            "metadata": dto.metadata.mapValues { jsonValue($0) },
        ]
        body["description"] = stringOrNull(dto.description)
        body["icon"] = stringOrNull(dto.icon)
        body["modelRef"] = stringOrNull(dto.modelRef)
        return body
    }

    private static func stringOrNull(_ value: String?) -> Any {
        if let value { return value }
        return NSNull()
    }

    private static func jsonValue(_ value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        case .array(let value): return value.map { jsonValue($0) }
        case .object(let value): return value.mapValues { jsonValue($0) }
        }
    }

    static func decodeInstance(_ data: Data) throws -> AgentInstanceDTO {
        do {
            return try JSONDecoder().decode(AgentInstanceDTO.self, from: data)
        } catch {
            throw AnyRouterError.badResponse
        }
    }

    static func decodePage(_ data: Data) throws -> AgentInstancePage {
        do {
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            let cursor = envelope.nextCursor.flatMap { $0.isEmpty ? nil : $0 }
            return AgentInstancePage(items: envelope.items, nextCursor: cursor)
        } catch {
            throw AnyRouterError.badResponse
        }
    }

    private struct Envelope: Decodable, Sendable {
        var items: [AgentInstanceSummary]
        var nextCursor: String?

        /// Missing `items` is an empty page; an absent or null cursor is the last page.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = try c.decodeIfPresent([AgentInstanceSummary].self, forKey: .items) ?? []
            nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
        }

        private enum CodingKeys: String, CodingKey {
            case items, nextCursor
        }
    }
}

/// AnyRouter takes a limited number of changes a minute for each user. This says nothing against the change that was refused.
/// `AgentRefused.Code.runLimit` is another thing: the limit that the user gave one agent.
struct AgentRateLimited: LocalizedError, Equatable {
    /// Seconds until AnyRouter takes changes again.
    let wait: TimeInterval

    /// Five minutes when the answer does not say how long, and at most an hour.
    init(retryAfter: String?) {
        wait = retryAfter.flatMap { Int($0) }.map { TimeInterval(min(max($0, 1), 3_600)) } ?? 300
    }

    var errorDescription: String? { "AnyRouter takes no more changes right now. Try again in a few minutes." }
}

/// An answer with a code the app acts on. Every other refusal stays `AnyRouterError.http`.
struct AgentRefused: LocalizedError, Equatable {
    enum Code: String {
        /// The agent was changed on another device since `baseUpdatedAt`.
        case agentConflict = "agent_conflict"
        /// Another device has the run of this slot.
        case runClaimed = "run_claimed"
        /// The run has ended and does not change again.
        case runFinal = "run_final"
        case agentPaused = "agent_paused"
        case runLimit = "agent_run_limit"
        case memoryLimit = "agent_memory_limit"
        case scheduleLimit = "agent_schedule_limit"
        /// The memory item or schedule was deleted. Only a write that says `restore` brings it back, and this app has none.
        case itemDeleted = "agent_item_deleted"
        /// The body is over 256 KB. The same one is refused again each time.
        case tooLarge = "request_too_large"
    }

    var code: Code
    var message: String
    var errorDescription: String? { message }

    static func read(_ data: Data, status: Int) -> AgentRefused? {
        // A gateway in between may refuse it too, without the code.
        if status == 413 { return AgentRefused(code: .tooLarge, message: AnyRouterError.message(from: data, status: status)) }
        guard status == 409 || status == 429, let body = try? JSONDecoder().decode(Body.self, from: data),
            let code = Code(rawValue: body.error.code)
        else { return nil }
        return AgentRefused(code: code, message: AnyRouterError.message(from: data, status: status))
    }

    private struct Body: Decodable {
        struct Failure: Decodable { var code: String }
        var error: Failure
    }
}

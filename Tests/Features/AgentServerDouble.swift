import Foundation
@testable import AnyRouter

/// `/api/v1/agent/instances` with an agent's memory, schedules and runs, kept in memory, with the server's rules that matter
/// to a sync: the list returns summaries, a repeated create returns the stored row unchanged, every write moves `updatedAt`
/// on the server's own clock, a patch of an old version is a conflict, a deleted item is not written again and keeps nothing of
/// what it was, a read of what changed looks a minute further back, an account's last agent takes the shared items with it, a
/// run counts from when the server got it, and an account sees its own rows only.
final class AgentServerDouble: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: [String: JSONValue]] = [:]
    /// Memory, schedules and runs by kind, then by id. `agent` is null for a shared memory item.
    private var parts: [String: [String: [String: JSONValue]]] = [:]
    private var clock: Int64
    private var log: [String] = []
    private var refusals: [String: (status: Int, code: String)] = [:]
    private var unlisted: Set<String> = []
    private var neverEnds = false
    private var partsNeverEnd = false
    /// How many more writes it takes in this minute. Nil: any number.
    private var writesLeft: Int?
    private var isOld = false
    private var signedIn = "user_a"
    private var hooks: [String: @Sendable (AgentServerDouble) -> Void] = [:]

    init(clock: Int64 = 1_000) { self.clock = clock }

    /// "GET", "POST" for the collection and "GET a1", "PATCH a1" for one agent.
    var requests: [String] { lock.withLock { log.filter { !$0.contains("/") } } }
    /// "GET a1/memory", "PUT a1/memory/m1" and the like.
    var partRequests: [String] { lock.withLock { log.filter { $0.contains("/") } } }

    /// What the server has of one item, nil when it has none.
    func part(_ kind: String, _ id: String) -> [String: JSONValue]? { lock.withLock { parts[kind]?[id] } }

    /// Another device writes one item of agent `agent`.
    func putPart(_ kind: String, _ id: String, of agent: String, _ fields: [String: JSONValue]) {
        lock.withLock { writePart(kind, id, agent, fields, for: signedIn) }
    }

    /// Another device deletes one item.
    func deletePart(_ kind: String, _ id: String) { lock.withLock { erasePart(kind, id) } }
    /// The rows go, tombstones too, as after 90 days.
    func forgetParts(_ kind: String) { lock.withLock { parts[kind] = nil } }
    /// One item is deleted, and its tombstone is gone too.
    func forgetPart(_ kind: String, _ id: String) { lock.withLock { parts[kind]?[id] = nil } }

    func put(_ id: String, name: String = "Bot", config: [String: JSONValue] = [:]) {
        lock.withLock { write(id, ["name": .string(name), "config": .object(config), "metadata": .object([:])], for: signedIn) }
    }

    /// Something that happens just before the next such request is answered, as when another device is faster.
    func beforeNext(_ request: String, _ hook: @escaping @Sendable (AgentServerDouble) -> Void) {
        lock.withLock { hooks[request] = hook }
    }

    /// The account whose session the app holds from now on.
    func signIn(_ account: String) { lock.withLock { signedIn = account } }
    /// A server from before `status` and `baseUpdatedAt`: it refuses a field it does not know.
    func beOld(_ on: Bool = true) { lock.withLock { isOld = on } }

    /// A session token of the signed-in account.
    func session() -> String { lock.withLock { agentSession(signedIn) } }

    func remove(_ id: String) { lock.withLock { drop(id) } }
    func refuse(_ request: String, status: Int?, code: String = "error") {
        lock.withLock { refusals[request] = status.map { ($0, code) } }
    }
    /// Agents that exist and are missing from the list, as when one moves to the first page while the next is read.
    func leaveOutOfTheList(_ id: String) { lock.withLock { _ = unlisted.insert(id) } }
    /// Every page names another one, so a client stops at its page limit.
    func neverFinishTheList() { lock.withLock { neverEnds = true } }
    func neverFinishTheParts(_ on: Bool = true) { lock.withLock { partsNeverEnd = on } }
    /// After `count` more writes it says "too many requests".
    func takeOnly(_ count: Int?) { lock.withLock { writesLeft = count } }

    func name(of id: String) -> String? { lock.withLock { rows[id]?["name"]?.string } }
    func config(of id: String) -> [String: JSONValue]? { lock.withLock { rows[id]?["config"]?.object } }

    func makeAPI() -> StubbedAPI { StubbedAPI { [self] in answer($0) } }

    private func answer(_ request: URLRequest) -> StubRegistry.Reply {
        let method = request.httpMethod ?? ""
        let id = (request.url?.path ?? "").replacingOccurrences(of: "/api/v1/agent/instances", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let body = (try? JSONDecoder().decode([String: JSONValue].self, from: agentRequestBody(request))) ?? [:]
        let bearer = (request.value(forHTTPHeaderField: "Authorization") ?? "").replacingOccurrences(of: "Bearer ", with: "")
        guard let account = AgentInstancesClient.accountID(of: bearer) else { return refused(401) }
        let entry = id.isEmpty ? method : "\(method) \(id)"
        let hook = lock.withLock { hooks.removeValue(forKey: entry) }
        hook?(self)
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        return lock.withLock {
            if method != "GET", let left = writesLeft {
                guard left > 0 else {
                    log.append("limited")
                    var reply = refused(429, code: "rate_limited")
                    reply.headers["Retry-After"] = "60"
                    return reply
                }
                writesLeft = left - 1
            }
            log.append(entry)
            if let refusal = refusals[entry] { return refused(refusal.status, code: refusal.code) }
            let path = id.split(separator: "/").map(String.init)
            if path.count > 1 {
                guard !isOld, rows[path[0]]?["owner"] == .string(account) else { return refused(404) }
                return answerPart(method, path[0], path[1], path.count > 2 ? path[2] : "", body, query, for: account)
            }
            if isOld, body["status"] != nil || body["baseUpdatedAt"] != nil { return refused(400) }
            if !id.isEmpty, rows[id]?["owner"] != .string(account) { return refused(404) }
            switch (method, id) {
            case ("GET", ""): return list(account)
            case ("POST", ""):
                let new = body["id"]?.string ?? ""
                if rows[new] == nil { write(new, body, for: account) }
                return rows[new]?["owner"] == .string(account) ? document(new) : refused(404)
            case ("GET", _): return document(id)
            case ("PATCH", _):
                if let base = body["baseUpdatedAt"], base != rows[id]?["updatedAt"] { return refused(409, code: "agent_conflict") }
                write(id, body.filter { $0.key != "baseUpdatedAt" }, for: account)
                return document(id)
            case ("DELETE", _):
                drop(id)
                return StubRegistry.Reply(status: 204)
            default: return refused(400)
            }
        }
    }

    private func answerPart(
        _ method: String, _ agent: String, _ kind: String, _ id: String, _ body: [String: JSONValue],
        _ query: [String: String], for account: String
    ) -> StubRegistry.Reply {
        let stored = parts[kind]?[id]
        switch (method, kind) {
        case ("GET", _):
            let since = query["since"].flatMap(Double.init)
            let isRuns = kind == "runs"
            let order = isRuns ? "startedAt" : "updatedAt"
            let mine = (parts[kind] ?? [:]).values.filter { row in
                guard row["owner"] == .string(account), row["agent"] == .string(agent) || row["agent"] == .null else { return false }
                guard kind == "memory" else { return true }
                guard let since else { return row["deletedAt"] == .null }
                return (row["updatedAt"]?.number ?? 0) >= since - 60_000
            }.sorted { ($0[order]?.number ?? 0) < ($1[order]?.number ?? 0) }
            let items = isRuns ? Array(mine.reversed()) : mine
            // Schedules have no pages.
            guard kind != "schedules" else { return json(.object(["items": .array(items.map { .object($0) }), "nextCursor": .null])) }
            let start = query["cursor"].flatMap(Int.init) ?? 0
            let end = start + (query["limit"].flatMap(Int.init) ?? 20)
            let page = items.dropFirst(start).prefix(end - start).map { JSONValue.object($0) }
            let hasMore = partsNeverEnd || end < items.count
            return json(.object(["items": .array(page), "nextCursor": hasMore ? .string(String(end)) : .null]))
        case ("PUT", _):
            if let deletedAt = stored?["deletedAt"], deletedAt != .null { return refused(409, code: "agent_item_deleted") }
            writePart(kind, id, agent, body, for: account)
        case ("POST", "runs"):
            let new = body["id"]?.string ?? ""
            if parts[kind]?[new] == nil {
                let slot = (body["scheduleId"], body["dueAt"])
                let claimed = (parts[kind] ?? [:]).values.contains { slot.0 != nil && $0["scheduleId"] == slot.0 && $0["dueAt"] == slot.1 }
                if claimed { return refused(409, code: "run_claimed") }
                if let schedule = slot.0?.string, parts["schedules"]?[schedule] == nil { return refused(404) }
                if rows[agent]?["status"] == .string("paused") { return refused(409, code: "agent_paused") }
                let dayAgo = Double(clock) - 86_400_000
                let today = (parts[kind] ?? [:]).values.filter { row in
                    row["agent"] == .string(agent) && (row["startedAt"]?.number ?? 0) > dayAgo
                }
                let limit = rows[agent]?["config"]?.object?["maxRunsPerDay"]?.number ?? 24
                if Double(today.count) >= limit { return refused(429, code: "agent_run_limit") }
                writePart(kind, new, agent, body, for: account)
            }
            return document(part: kind, new)
        case ("PATCH", "runs"):
            guard let status = stored?["status"]?.string else { return refused(404) }
            if ["done", "failed", "cancelled"].contains(status) { return refused(409, code: "run_final") }
            writePart(kind, id, agent, body, for: account)
        case ("DELETE", _):
            guard stored != nil else { return refused(404) }
            erasePart(kind, id)
            return StubRegistry.Reply(status: 204)
        default: return refused(400)
        }
        return document(part: kind, id)
    }

    private func writePart(_ kind: String, _ id: String, _ agent: String, _ fields: [String: JSONValue], for account: String) {
        clock += 1_000
        let isShared = fields["scope"] == .string("user")
        var row = parts[kind]?[id] ?? [
            "id": .string(id), "createdAt": .number(Double(clock)), "startedAt": .number(Double(clock)), "status": .string("running"),
            "usage": .object(["input": .number(0), "output": .number(0)]), "toolCalls": .number(0), "trigger": .string("manual"),
        ]
        row.merge(fields) { _, new in new }
        (row["updatedAt"], row["deletedAt"]) = (.number(Double(clock)), .null)
        (row["owner"], row["agent"]) = (.string(account), isShared ? .null : .string(agent))
        parts[kind, default: [:]][id] = row
    }

    private func drop(_ id: String) {
        guard let owner = rows.removeValue(forKey: id)?["owner"] else { return }
        let isLast = !rows.values.contains { $0["owner"] == owner }
        for kind in parts.keys {
            parts[kind] = parts[kind]?.filter { _, row in
                row["agent"] != .string(id) && !(isLast && row["owner"] == owner && row["agent"] == .null)
            }
        }
    }

    private func erasePart(_ kind: String, _ id: String) {
        clock += 1_000
        let empty: [String: JSONValue] = kind == "memory"
            ? ["kind": .string(""), "text": .string("")]
            : [
                "title": .string(""), "prompt": .string(""), "timezone": .string("UTC"), "enabled": .bool(false),
                "rule": .object(["kind": .string("once"), "at": .number(0)]),
            ]
        parts[kind]?[id]?.merge(empty) { _, new in new }
        parts[kind]?[id]?["deletedAt"] = .number(Double(clock))
        parts[kind]?[id]?["updatedAt"] = .number(Double(clock))
    }

    private func document(part kind: String, _ id: String) -> StubRegistry.Reply {
        parts[kind]?[id].map { json(.object($0)) } ?? refused(404)
    }

    private func write(_ id: String, _ fields: [String: JSONValue], for account: String) {
        clock += 1_000
        var row = rows[id] ?? ["id": .string(id), "createdAt": .number(Double(clock))]
        row.merge(fields) { _, new in new }
        row["updatedAt"] = .number(Double(clock))
        row["owner"] = .string(account)
        rows[id] = row
    }

    private func list(_ account: String) -> StubRegistry.Reply {
        let mine = rows.values.filter { $0["owner"] == .string(account) && !unlisted.contains($0["id"]?.string ?? "") }
        let items = mine.map { row in
            JSONValue.object(row.filter { $0.key != "config" && $0.key != "metadata" })
        }
        return json(.object(["items": .array(items), "nextCursor": neverEnds ? .string("more") : .null]))
    }

    private func document(_ id: String) -> StubRegistry.Reply {
        rows[id].map { json(.object($0)) } ?? refused(404)
    }

    private func refused(_ status: Int, code: String = "error") -> StubRegistry.Reply {
        var reply = json(.object(["error": .object(["code": .string(code), "message": .string("Refused \(status)")])]))
        reply.status = status
        return reply
    }

    private func json(_ value: JSONValue) -> StubRegistry.Reply {
        StubRegistry.Reply(body: (try? JSONEncoder().encode(value)) ?? Data())
    }
}

/// A session token that names an account, as Clerk's do in `sub`.
func agentSession(_ account: String) -> String {
    let claims = Data(#"{"sub":"\#(account)"}"#.utf8).base64EncodedString()
    let part = claims.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    return "e30.\(part).c2ln"
}

/// URLSession hands a stubbed request its body as a stream.
func agentRequestBody(_ request: URLRequest) -> Data {
    var data = request.httpBody ?? Data()
    guard let stream = request.httpBodyStream else { return data }
    stream.open()
    defer { stream.close() }
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

import Foundation
@testable import AnyRouter

/// `/api/v1/agent/instances` in memory, with the server's rules that matter to a sync: the list returns summaries, a
/// repeated create returns the stored row unchanged, every write moves `updatedAt` on the server's own clock, a patch of an
/// old version is a conflict, and an account sees its own rows only.
final class AgentServerDouble: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: [String: JSONValue]] = [:]
    private var clock: Int64
    private var log: [String] = []
    private var refusals: [String: Int] = [:]
    private var unlisted: Set<String> = []
    private var neverEnds = false
    private var isOld = false
    private var signedIn = "user_a"
    private var hooks: [String: @Sendable (AgentServerDouble) -> Void] = [:]

    init(clock: Int64 = 1_000) { self.clock = clock }

    /// "GET", "POST" for the collection and "GET a1", "PATCH a1" for one agent.
    var requests: [String] { lock.withLock { log } }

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

    func remove(_ id: String) { lock.withLock { _ = rows.removeValue(forKey: id) } }
    func refuse(_ request: String, status: Int?) { lock.withLock { refusals[request] = status } }
    /// Agents that exist and are missing from the list, as when one moves to the first page while the next is read.
    func leaveOutOfTheList(_ id: String) { lock.withLock { _ = unlisted.insert(id) } }
    /// Every page names another one, so a client stops at its page limit.
    func neverFinishTheList() { lock.withLock { neverEnds = true } }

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
        return lock.withLock {
            log.append(entry)
            if let status = refusals[entry] { return refused(status) }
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
                rows[id] = nil
                return StubRegistry.Reply(status: 204)
            default: return refused(400)
            }
        }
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

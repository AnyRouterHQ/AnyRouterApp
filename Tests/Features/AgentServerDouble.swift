import Foundation
@testable import AnyRouter

/// `/api/v1/agent/instances` in memory, with the server's rules that matter to a sync: the list returns summaries, a
/// repeated create returns the stored row unchanged, and every write moves `updatedAt` on the server's own clock.
final class AgentServerDouble: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: [String: JSONValue]] = [:]
    private var clock: Int64
    private var log: [String] = []
    private var refusals: [String: Int] = [:]
    private var unlisted: Set<String> = []
    private var neverEnds = false

    init(clock: Int64 = 1_000) { self.clock = clock }

    /// "GET", "POST" for the collection and "GET a1", "PATCH a1" for one agent.
    var requests: [String] { lock.withLock { log } }

    func put(_ id: String, name: String = "Bot", config: [String: JSONValue] = [:]) {
        lock.withLock { write(id, ["name": .string(name), "config": .object(config), "metadata": .object([:])]) }
    }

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
        return lock.withLock {
            let entry = id.isEmpty ? method : "\(method) \(id)"
            log.append(entry)
            if let status = refusals[entry] { return refused(status) }
            switch (method, id) {
            case ("GET", ""): return list()
            case ("POST", ""):
                let new = body["id"]?.string ?? ""
                if rows[new] == nil { write(new, body) }
                return document(new)
            case ("GET", _): return document(id)
            case ("PATCH", _):
                guard rows[id] != nil else { return refused(404) }
                write(id, body)
                return document(id)
            case ("DELETE", _):
                return rows.removeValue(forKey: id) == nil ? refused(404) : StubRegistry.Reply(status: 204)
            default: return refused(400)
            }
        }
    }

    private func write(_ id: String, _ fields: [String: JSONValue]) {
        clock += 1_000
        var row = rows[id] ?? ["id": .string(id), "createdAt": .number(Double(clock))]
        row.merge(fields) { _, new in new }
        row["updatedAt"] = .number(Double(clock))
        rows[id] = row
    }

    private func list() -> StubRegistry.Reply {
        let items = rows.values.filter { !unlisted.contains($0["id"]?.string ?? "") }.map { row in
            JSONValue.object(row.filter { $0.key != "config" && $0.key != "metadata" })
        }
        return json(.object(["items": .array(items), "nextCursor": neverEnds ? .string("more") : .null]))
    }

    private func document(_ id: String) -> StubRegistry.Reply {
        rows[id].map { json(.object($0)) } ?? refused(404)
    }

    private func refused(_ status: Int) -> StubRegistry.Reply {
        var reply = json(.object(["error": .object(["message": .string("Refused \(status)")])]))
        reply.status = status
        return reply
    }

    private func json(_ value: JSONValue) -> StubRegistry.Reply {
        StubRegistry.Reply(body: (try? JSONEncoder().encode(value)) ?? Data())
    }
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

import Foundation
import Testing
@testable import AnyRouter

/// What the server got, per test: each request with its body.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [(method: String, path: String, query: String?, body: JSONValue?, auth: String?)] = []

    func add(_ request: URLRequest) {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                bytes.append(buffer, count: count)
            }
            stream.close()
            data = bytes
        }
        let body = data.flatMap { JSONValue.parse(String(decoding: $0, as: UTF8.self)) }
        lock.withLock {
            seen.append((request.httpMethod ?? "GET", request.url?.path ?? "", request.url?.query, body,
                         request.value(forHTTPHeaderField: "Authorization")))
        }
    }

    var requests: [(method: String, path: String, query: String?, body: JSONValue?, auth: String?)] { lock.withLock { seen } }
    var paths: [String] { requests.map { "\($0.method) \($0.path)" } }
}

private struct Key: TokenStoring {
    var key: String? = "sk-ar-test"
    func token() -> String? { key }
    func clear() {}
}

private func json(_ text: String, status: Int = 200) -> StubRegistry.Reply {
    StubRegistry.Reply(status: status, body: Data(text.utf8))
}

private let publishedText = #"{"id":"k3Vx9TqLm2Ab7Zcd","version":1,"url":"https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd","visibility":"private"}"#

/// The Artifacts REST contract from https://anyrouter.dev/docs/api-reference/artifacts, against a stubbed server.
struct ArtifactsServiceTests {
    private func makeClient(_ handler: @escaping @Sendable (URLRequest) -> StubRegistry.Reply, key: String? = "sk-ar-test")
        -> (AnyRouterArtifacts, Recorder) {
        let recorder = Recorder()
        let api = StubbedAPI { request in
            recorder.add(request)
            return handler(request)
        }
        return (AnyRouterArtifacts(tokens: Key(key: key), config: api.config, session: api.session), recorder)
    }

    @Test func aSmallArtifactPublishesInlineAndAlwaysPrivate() async throws {
        let (client, recorder) = makeClient { _ in json(publishedText, status: 201) }
        let files = ["index.html": Data("<h1>Hi</h1>".utf8), "logo.bin": Data([0xff, 0xfe])]
        let published = try await client.publish(title: "Hello", entryPath: "index.html", files: files)
        #expect(published == PublishedArtifact(id: "k3Vx9TqLm2Ab7Zcd", version: 1, visibility: .private))
        let sent = try #require(recorder.requests.first)
        #expect(sent.method == "POST" && sent.path == "/api/v1/artifacts" && sent.auth == "Bearer sk-ar-test")
        #expect(sent.body?["visibility"]?.string == "private", "the app never publishes anything but private")
        #expect(sent.body?["title"]?.string == "Hello" && sent.body?["entry_path"]?.string == "index.html")
        #expect(sent.body?["files"]?["index.html"] == .object(["content": .string("<h1>Hi</h1>"), "encoding": .string("utf8")]))
        #expect(sent.body?["files"]?["logo.bin"]?["encoding"]?.string == "base64")
    }

    @Test func overTenMegabytesUsesTheFolderFlowAndALostCommitIsSentAgain() async throws {
        let commits = Counter()
        let (client, recorder) = makeClient { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/commit") {
                return commits.next() == 1 ? json(#"{"error":{"code":"internal","message":"try again"}}"#, status: 502) : json(publishedText, status: 201)
            }
            if request.httpMethod == "PUT" { return json("{}") }
            let host = request.url?.host ?? ""
            return json(#"{"upload_id":"up_1","expires_at":"2026-12-01T00:00:00Z","missing":[{"path":"big.js","sha256":"x","size":10000001,"put_url":"https://\#(host)/api/v1/artifacts/uploads/up_1/files/abc"}]}"#, status: 202)
        }
        let big = Data(repeating: 0x61, count: ArtifactsAPILogic.inlineLimit + 1)
        let small = Data("<h1>Hi</h1>".utf8)
        let published = try await client.publish(title: "Big", entryPath: "index.html", files: ["index.html": small, "big.js": big])
        #expect(published.id == "k3Vx9TqLm2Ab7Zcd")
        #expect(recorder.paths == ["POST /api/v1/artifacts", "PUT /api/v1/artifacts/uploads/up_1/files/abc",
                                   "POST /api/v1/artifacts/uploads/up_1/commit", "POST /api/v1/artifacts/uploads/up_1/commit"])
        let manifest = try #require(recorder.requests.first?.body?["manifest"]?.array)
        #expect(manifest.map { $0["path"]?.string } == ["big.js", "index.html"], "only paths, sizes and hashes, no file bodies")
        #expect(manifest.last?["sha256"]?.string == ArtifactsAPILogic.sha256(small) && manifest.last?["size"]?.number == Double(small.count))
        #expect(recorder.requests.first?.body?["visibility"]?.string == "private")
    }

    @Test func aNewVersionSendsItsBaseAndRemovalsAndAConflictNamesTheCurrentVersion() async throws {
        let calls = Counter()
        let (client, recorder) = makeClient { _ in
            calls.next() == 1
                ? json(#"{"id":"k3Vx9TqLm2Ab7Zcd","version":2,"url":"u","visibility":"unlisted"}"#, status: 201)
                : json(#"{"error":{"code":"version_conflict","message":"Someone published version 3 first.","current_version":3}}"#, status: 409)
        }
        let next = try await client.publishVersion(id: "k3Vx9TqLm2Ab7Zcd", base: 1, files: ["index.html": Data("v2".utf8), "old.css": nil])
        #expect(next.version == 2 && next.visibility == .unlisted)
        let sent = try #require(recorder.requests.first)
        #expect(sent.path == "/api/v1/artifacts/k3Vx9TqLm2Ab7Zcd/versions" && sent.body?["base_version"]?.number == 1)
        #expect(sent.body?["files"]?["old.css"] == .null && sent.body?["files"]?["index.html"]?["content"]?.string == "v2")
        await #expect(throws: ArtifactsError.versionConflict(current: 3)) {
            try await client.publishVersion(id: "k3Vx9TqLm2Ab7Zcd", base: 1, files: ["index.html": Data("v2".utf8)])
        }
    }

    @Test func visibilityIsAPatchOfThatOneField() async throws {
        let (client, recorder) = makeClient { _ in json(#"{"id":"k3Vx9TqLm2Ab7Zcd","visibility":"unlisted"}"#) }
        try await client.setVisibility(id: "k3Vx9TqLm2Ab7Zcd", .unlisted)
        let sent = try #require(recorder.requests.first)
        #expect(sent.method == "PATCH" && sent.path == "/api/v1/artifacts/k3Vx9TqLm2Ab7Zcd")
        #expect(sent.body == .object(["visibility": .string("unlisted")]))
    }

    @Test func theListPagesWithItsCursor() async throws {
        let (client, recorder) = makeClient { request in
            request.url?.query?.contains("cursor=c2") == true
                ? json(#"{"data":[{"id":"b","title":"Two"}],"next_cursor":null}"#)
                : json(#"{"data":[{"id":"a","title":"One","visibility":"public","version":4}],"next_cursor":"c2"}"#)
        }
        let first = try await client.list(cursor: nil, limit: 25)
        #expect(first == ArtifactPage(items: [RemoteArtifact(id: "a", title: "One", visibility: .public, version: 4)], nextCursor: "c2"))
        let second = try await client.list(cursor: first.nextCursor, limit: 25)
        #expect(second.items.map(\.id) == ["b"] && second.nextCursor == nil)
        #expect(recorder.requests.map(\.query) == ["limit=25", "limit=25&cursor=c2"])
    }

    @Test func aReadGivesTheFileListAndFilesAndDownloadsComeAsBytes() async throws {
        let (client, recorder) = makeClient { request in
            switch request.url?.path ?? "" {
            case "/api/v1/artifacts/a": json(#"{"id":"a","title":"One","current_version":2,"entry_path":"index.html","files":[{"path":"index.html"},"app.js"]}"#)
            default: json("<h1>Hi</h1>")
            }
        }
        let read = try await client.artifact(id: "a")
        #expect(read == RemoteArtifact(id: "a", title: "One", visibility: nil, version: 2, entryPath: "index.html", files: ["index.html", "app.js"]))
        #expect(try await client.file(id: "a", path: "css/site.css") == Data("<h1>Hi</h1>".utf8))
        #expect(try await client.download(id: "b") == Data("<h1>Hi</h1>".utf8))
        try await client.delete(id: "a")
        #expect(recorder.paths.suffix(3) == ["GET /api/v1/artifacts/a/files/css/site.css", "GET /api/v1/artifacts/b/download", "DELETE /api/v1/artifacts/a"])
    }

    @Test func refusalsBecomeErrorsTheAppCanExplain() async throws {
        let replies: [(StubRegistry.Reply, ArtifactsError)] = [
            (json(#"{"error":{"code":"account_too_new","message":"Wait a day."}}"#, status: 403), .accountTooNew),
            (json(#"{"error":{"code":"rate_limited","message":"Slow down."}}"#, status: 429), .rateLimited),
            (json(#"{"error":{"code":"inline_too_large","message":"Over 10 MB."}}"#, status: 413), .tooLarge("Over 10 MB.")),
            (json(#"{"error":{"code":"not_found","message":"No."}}"#, status: 404), .notFound),
            (json(#"{"error":{"code":"invalid_entry","message":"Set entry_path."}}"#, status: 400), .refused(status: 400, message: "Set entry_path.")),
        ]
        for (reply, expected) in replies {
            let (api, _) = makeClient { _ in reply }
            await #expect(throws: expected) { try await api.setVisibility(id: "a", .public) }
        }
        let (signedOut, recorder) = makeClient({ _ in json("{}") }, key: nil)
        await #expect(throws: AnyRouterError.signedOut) { try await signedOut.delete(id: "a") }
        #expect(recorder.requests.isEmpty, "no key, no request")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}

/// Bodies, parsing and error texts, without the network.
struct ArtifactsAPILogicTests {
    @Test func badBodiesAreBadResponses() {
        for text in ["", "{}", #"{"id":"a","version":"x","visibility":"private"}"#] {
            #expect(throws: AnyRouterError.badResponse) { try ArtifactsAPILogic.published(Data(text.utf8)) }
        }
        #expect(throws: AnyRouterError.badResponse) { try ArtifactsAPILogic.upload(Data("{}".utf8)) }
        #expect(throws: AnyRouterError.badResponse) {
            try ArtifactsAPILogic.upload(Data(#"{"upload_id":"u","missing":[{"path":"a"}]}"#.utf8))
        }
        #expect(throws: AnyRouterError.badResponse) { try ArtifactsAPILogic.page(Data(#"{"items":[]}"#.utf8)) }
        #expect(throws: AnyRouterError.badResponse) { try ArtifactsAPILogic.artifact(Data(#"{"title":"no id"}"#.utf8)) }
    }

    @Test func aReadWithMissingFieldsKeepsWhatItHas() {
        #expect(ArtifactsAPILogic.remote(.object(["id": .string("a")])) == RemoteArtifact(id: "a", title: "Untitled"))
        #expect(ArtifactsAPILogic.remote(.object(["title": .string("x")])) == nil)
    }

    @Test func onlyALostCommitIsSentAgain() {
        #expect(ArtifactsAPILogic.isLost(URLError(.networkConnectionLost)))
        #expect(ArtifactsAPILogic.isLost(ArtifactsError.refused(status: 502, message: "")))
        #expect(!ArtifactsAPILogic.isLost(ArtifactsError.refused(status: 400, message: "")))
        #expect(!ArtifactsAPILogic.isLost(ArtifactsError.rateLimited))
        #expect(!ArtifactsAPILogic.isLost(AnyRouterError.badResponse))
    }

    @Test func eachErrorSaysWhatToDo() {
        #expect(ArtifactsError.versionConflict(current: 3).errorDescription?.contains("(3)") == true)
        #expect(ArtifactsError.versionConflict(current: nil).errorDescription?.hasPrefix("A newer version was published") == true)
        #expect(ArtifactsError.accountTooNew.errorDescription?.contains("Unlisted works now") == true)
        #expect(ArtifactsError.rateLimited.errorDescription?.contains("20 an hour") == true)
        #expect(ArtifactsError.tooLarge("Over 10 MB.").errorDescription == "Over 10 MB.")
        #expect(ArtifactsError.notFound.errorDescription?.contains("not yours") == true)
        #expect(ArtifactsError.refused(status: 400, message: "Set entry_path.").errorDescription == "Set entry_path.")
    }

    @Test func theHashIsHexSHA256() {
        #expect(ArtifactsAPILogic.sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(!ArtifactsAPILogic.usesFolderFlow(["a": Data(count: ArtifactsAPILogic.inlineLimit)]))
    }
}

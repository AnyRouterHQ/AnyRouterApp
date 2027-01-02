import Foundation
import Testing

@testable import AnyRouter

/// The catalog as the gateway serves it: a body with an ETag, and a 304 for a request that names it. The ETag depends on
/// the key, because the list does.
private final class CatalogServer: @unchecked Sendable {
    private let lock = NSLock()
    private var bodyRaw: String
    private var seenRaw: [URLRequest] = []
    private var repliesRaw: [Int] = []

    init(_ body: String) { bodyRaw = body }

    var body: String {
        get { lock.withLock { bodyRaw } }
        set { lock.withLock { bodyRaw = newValue } }
    }
    var seen: [URLRequest] { lock.withLock { seenRaw } }
    var statuses: [Int] { lock.withLock { repliesRaw } }
    var sentTags: [String?] { seen.map { $0.value(forHTTPHeaderField: "If-None-Match") } }

    func answer(_ request: URLRequest) -> StubRegistry.Reply {
        lock.withLock {
            let etag = "W/\"\(request.value(forHTTPHeaderField: "Authorization") ?? "-")|\(bodyRaw.utf8.count)\""
            let isKnown = request.value(forHTTPHeaderField: "If-None-Match") == etag
            seenRaw.append(request)
            repliesRaw.append(isKnown ? 304 : 200)
            return StubRegistry.Reply(
                status: isKnown ? 304 : 200, body: isKnown ? Data() : Data(bodyRaw.utf8), headers: ["ETag": etag])
        }
    }
}

struct ModelCatalogCacheTests {
    private let server = CatalogServer(#"{"data":[{"id":"openai/one","category":"text"},{"id":"x/embed","category":"embedding"}]}"#)
    private let file = makeTempDirectory().appending(path: "CloudModels/catalog")

    /// An engine on the same saved file, as the next launch makes one.
    private func launch(_ tokens: FakeTokens, api: StubbedAPI) -> AnyRouterEngine {
        AnyRouterEngine(tokens: tokens, config: api.config, session: api.session, catalog: ModelCatalogCache(file: file))
    }

    private func api() -> StubbedAPI { StubbedAPI { [server] in server.answer($0) } }

    @Test func theRequestNamesEveryFieldTheAppReads() async throws {
        let engine = launch(FakeTokens("sk-ar-1"), api: api())
        _ = try await engine.modelsByKind()
        let request = try #require(server.seen.first)
        let url = try #require(request.url)
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.path == "/api/v1/models")
        #expect(query.map(\.name) == ["fields"])
        let asked = Set(query.compactMap(\.value).flatMap { $0.split(separator: ",") }.map(String.init))
        #expect(asked == Set(ModelsResponse.Item.CodingKeys.allCases.map(\.rawValue)).subtracting(["id"]))
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ar-1")
        #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == nil, "URLSession asks for what it can unpack")
        #expect(server.sentTags == [nil], "nothing is saved yet")
    }

    @Test func anUnchangedCatalogIsNotSentAgain() async throws {
        let engine = launch(FakeTokens("sk-ar-1"), api: api())
        let first = try await engine.modelsByKind()
        let second = try await engine.modelsByKind()
        #expect(server.statuses == [200, 304])
        #expect(first == second)
        #expect(second[.chat]?.map(\.wireID) == ["openai/one"] && second[.embedding]?.count == 1)
    }

    @Test func aChangedCatalogReplacesTheSavedOne() async throws {
        let engine = launch(FakeTokens("sk-ar-1"), api: api())
        _ = try await engine.modelsByKind()
        server.body = #"{"data":[{"id":"openai/one-and-a-half","category":"text"}]}"#
        #expect(try await engine.availableModels().map(\.wireID) == ["openai/one-and-a-half"])
        #expect(try await engine.availableModels().map(\.wireID) == ["openai/one-and-a-half"])
        #expect(server.statuses == [200, 200, 304])
    }

    @Test func theNextLaunchHasTheListAndItsTag() async throws {
        let api = api()
        let models = try await launch(FakeTokens("sk-ar-1"), api: api).modelsByKind()
        let next = launch(FakeTokens("sk-ar-1"), api: api)
        #expect(await next.savedModelsByKind() == models, "before any request")
        #expect(server.seen.count == 1)
        #expect(try await next.modelsByKind() == models)
        #expect(server.statuses == [200, 304])
    }

    @Test func anotherKeyStartsFromItsOwnList() async throws {
        let api = api()
        _ = try await launch(FakeTokens("sk-ar-1"), api: api).modelsByKind()
        _ = try await launch(FakeTokens("sk-ar-2"), api: api).modelsByKind()
        let signedOut = try await launch(FakeTokens(nil), api: api).availableModels()
        #expect(server.sentTags == [nil, nil, nil], "a tag goes only with the key it came for")
        #expect(signedOut.allSatisfy { !$0.isInstalled })
        let saved = try #require(await launch(FakeTokens(nil), api: api).savedModelsByKind()?[.chat])
        #expect(saved.map(\.isInstalled) == [false], "the saved list remembers that it was read without a key")
        let bytes = try Data(contentsOf: file)
        #expect(bytes.range(of: Data("sk-ar".utf8)) == nil, "the key is not in the file")
    }

    @Test func anotherAddressStartsFromItsOwnList() async throws {
        let (first, second) = (api(), api())
        _ = try await launch(FakeTokens("sk-ar-1"), api: first).modelsByKind()
        _ = try await launch(FakeTokens("sk-ar-1"), api: second).modelsByKind()
        #expect(server.sentTags == [nil, nil])
    }

    @Test func aFailedRequestKeepsTheSavedList() async throws {
        let models = try await launch(FakeTokens("sk-ar-1"), api: api()).modelsByKind()
        let down = StubbedAPI { _ in StubRegistry.Reply(status: 503, body: Data("{}".utf8)) }
        let engine = launch(FakeTokens("sk-ar-1"), api: down)
        await #expect(throws: AnyRouterError.self) { _ = try await engine.modelsByKind() }
        #expect(await engine.savedModelsByKind() == models)
    }

    @Test func aForgottenListIsGoneNowAndOnTheNextLaunch() async throws {
        let api = api()
        let engine = launch(FakeTokens("sk-ar-1"), api: api)
        _ = try await engine.modelsByKind()
        await engine.forgetSavedModels()
        #expect(await engine.savedModelsByKind() == nil)
        #expect(await launch(FakeTokens("sk-ar-1"), api: api).savedModelsByKind() == nil)
        _ = try await engine.modelsByKind()
        #expect(server.sentTags == [nil, nil])
    }

    @Test func anAnswerOnItsWayAtASignOutIsNotSaved() async {
        let cache = ModelCatalogCache(file: file)
        let epoch = await cache.open().epoch
        await cache.forget()
        let stamp = ModelCatalogCache.Stamp(url: URL(string: "https://example.org")!, key: "sk-ar-1")
        await cache.save(Data("{}".utf8), models: [:], stamp: stamp, epoch: epoch)
        #expect(await cache.open().saved == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// The tag is right but the body is damaged: a 304 would leave the person without a list for good.
    @Test func aSavedBodyThatDoesNotReadIsAskedForAgain() async throws {
        let api = api()
        _ = try await launch(FakeTokens("sk-ar-1"), api: api).modelsByKind()
        let bytes = try Data(contentsOf: file)
        let end = try #require(bytes.firstIndex(of: UInt8(ascii: "\n")))
        try (bytes[...end] + Data("{\"data\":".utf8)).write(to: file)
        let next = launch(FakeTokens("sk-ar-1"), api: api)
        #expect(await next.savedModelsByKind() == nil)
        #expect(try await next.availableModels().map(\.wireID) == ["openai/one"])
        #expect(server.statuses == [200, 304, 200])
    }

    @Test func aFileWithoutAStampIsIgnored() async throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for text in ["no line end", "not a stamp\n{\"data\":[]}"] {
            try Data(text.utf8).write(to: file)
            #expect(await launch(FakeTokens(nil), api: api()).savedModelsByKind() == nil)
        }
    }

    @Test func theProvidersLogoIsReadFromTheLiveShape() throws {
        let body = ##"""
            {"data":[
              {"id":"thedrummer/x","logos":{"provider":"https://anyrouter.dev/api/v1/logos/providers/thedrummer.svg?v=1","family":null,"mono":true,"color":null}},
              {"id":"a/none","logos":null},
              {"id":"a/absent"},
              {"id":"a/odd","logos":"https://example.org/a.svg"},
              {"id":"a/null-provider","logos":{"provider":null}}
            ]}
            """##
        let models = try JSONDecoder().decode(ModelsResponse.self, from: Data(body.utf8)).descriptors(usable: true)
        #expect(models.count == 5, "an odd logo never drops the model")
        #expect(models.map { $0.cloud?.logoURL?.absoluteString } == [
            "https://anyrouter.dev/api/v1/logos/providers/thedrummer.svg?v=1", nil, nil, nil, nil,
        ])
    }
}

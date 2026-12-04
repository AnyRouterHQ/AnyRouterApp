import Foundation
import Testing
@testable import AnyRouter

/// Opening an artifact AnyRouter draws: the app asks for the viewer's address with its key in a header, loads that
/// address, and keeps the page for the next open. The key must never be part of the address.
struct ArtifactPreviewLoaderTests {
    private let cache = ArtifactPreviewCache(root: makeTempDirectory().appending(path: "ArtifactPreviews"))

    private func stub(page status: Int = 200) -> StubbedAPI {
        let host = HostBox()
        let api = StubbedAPI { request in
            let path = request.url?.path ?? ""
            if path == "/api/v1/artifacts/abc123/view" {
                let ok = request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == "Bearer key-1"
                let body = ##"{"content_url":"https://\##(host.value)/api/v1/artifacts/raw/s/tok/abc123/v2/index.html","expires_at":"2026-12-04T00:10:00Z","id":"abc123"}"##
                return ok ? StubRegistry.Reply(body: Data(body.utf8)) : StubRegistry.Reply(status: 400)
            }
            let anonymous = request.value(forHTTPHeaderField: "Authorization") == nil
            return StubRegistry.Reply(status: anonymous ? status : 400, body: Data("<h1>Drawn</h1>".utf8))
        }
        host.value = api.host
        return api
    }

    private func loader(_ api: StubbedAPI) -> ArtifactPreviewLoader {
        ArtifactPreviewLoader(client: ArtifactsClient(config: api.config, session: api.session), cache: cache)
    }

    @Test func loadAsksForTheViewersAddressAndSavesItsPage() async throws {
        let api = stub()
        let url = try await loader(api).load("abc123", tokens: FakeTokens("key-1"))
        #expect(url.absoluteString == "https://\(api.host)/api/v1/artifacts/raw/s/tok/abc123/v2/index.html")
        #expect(!url.absoluteString.contains("key-1"), "the key is never in the address")
        let file = try #require(cache.page(of: "abc123"))
        #expect(try Data(contentsOf: file) == Data("<h1>Drawn</h1>".utf8))
    }

    @Test func aPageThatDoesNotComeIsNotSavedAndTheAddressStillReturns() async throws {
        let url = try await loader(stub(page: 404)).load("abc123", tokens: FakeTokens("key-1"))
        #expect(url.path.hasSuffix("/index.html"))
        #expect(cache.page(of: "abc123") == nil)
        let unreachable = try #require(URL(string: "https://no-such-host-\(UUID().uuidString.lowercased()).test/x"))
        await loader(stub()).save(unreachable, for: "abc123")
        #expect(cache.page(of: "abc123") == nil)
    }

    @Test func viewNeedsAKeyAndKeepsTheServersRefusal() async {
        let none = StubbedAPI { _ in Issue.record("no request without a key"); return StubRegistry.Reply(status: 500) }
        await #expect(throws: AnyRouterError.signedOut) { try await loader(none).load("abc123", tokens: FakeTokens(nil)) }
        let gone = StubbedAPI { _ in StubRegistry.Reply(status: 404, body: Data(##"{"error":{"message":"Artifact not found."}}"##.utf8)) }
        await #expect(throws: AnyRouterError.http(status: 404, message: "Artifact not found.")) {
            try await loader(gone).load("abc123", tokens: FakeTokens("key-1"))
        }
    }

    /// Only an https address is ever handed to the web view.
    @Test func theViewersAddressMustBeHTTPS() throws {
        let good = try ArtifactsClient.parseView(Data(##"{"content_url":"https://anyrouter.dev/api/v1/artifacts/raw/abc/v1/a.html"}"##.utf8))
        #expect(good.host == "anyrouter.dev")
        let bad = ["", "[]", "{}", ##"{"content_url":7}"##, ##"{"content_url":"http://anyrouter.dev/x"}"##,
                   ##"{"content_url":"file:///etc/hosts"}"##, ##"{"content_url":"not a url"}"##]
        for text in bad {
            #expect(throws: AnyRouterError.badResponse, "\(text)") { try ArtifactsClient.parseView(Data(text.utf8)) }
        }
    }

    @Test func theDefaultLoaderTalksToAnyRouterAndUsesTheSharedCache() {
        let loader = ArtifactPreviewLoader()
        #expect(loader.client.config.baseURL == AnyRouterConfig.standard.baseURL && loader.cache.root == ArtifactPreviewCache.shared.root)
    }
}

private final class HostBox: @unchecked Sendable {
    private let lock = NSLock()
    private var host = ""
    var value: String {
        get { lock.withLock { host } }
        set { lock.withLock { host = newValue } }
    }
}

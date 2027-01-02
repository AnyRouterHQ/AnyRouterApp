import Foundation
import Testing
@testable import AnyRouter

/// The account card and the cloud list show the last known values at launch, then refresh. Nothing of a signed-out
/// person, and never the token, is left behind.
@MainActor
struct AccountSummaryCacheTests {
    private let me = Data(#"{"name":"Ada","email":"ada@example.com","balance":7.5}"#.utf8)

    private func loader(status: Int = 200, body: Data? = nil) -> AccountSummaryLoader {
        let answer = body ?? me
        return AccountSummaryLoader(fetch: { request in
            request.url?.lastPathComponent == "me" ? (answer, status) : (Data(), 403)
        })
    }

    private func signedIn() -> AnyRouterAuth {
        AnyRouterAuth(store: SpyTokenStore(tokens: ["sk-ar-secret"]))
    }

    @Test func aRefreshSavesTheSummaryAndTheNextLaunchShowsItAtOnce() async throws {
        let defaults = testDefaults()
        let first = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults)
        await first.refreshSummary()
        #expect(first.summary?.title == "Ada")

        let next = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(status: 500), cache: defaults)
        #expect(next.summary?.title == "Ada", "shown before any network call")
        #expect(next.summary?.credits?.balance == 7.5)
    }

    @Test func theCacheNeverHoldsTheToken() async throws {
        let defaults = testDefaults()
        let adapter = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults)
        await adapter.refreshSummary()
        let stored = try #require(defaults.data(forKey: AnyRouterAccountAdapter.summaryCacheKey))
        #expect(!String(decoding: stored, as: UTF8.self).contains("sk-ar-secret"))
    }

    @Test func aFreshSummaryReplacesTheCachedOne() async throws {
        let defaults = testDefaults()
        await AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults).refreshSummary()
        let renamed = Data(#"{"name":"Grace"}"#.utf8)
        let next = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(body: renamed), cache: defaults)
        #expect(next.summary?.title == "Ada")
        await next.refreshSummary()
        #expect(next.summary?.title == "Grace")
        #expect(AnyRouterAccountAdapter(auth: signedIn(), cache: defaults).summary?.title == "Grace")
    }

    @Test func aFailedRefreshKeepsTheCachedSummary() async throws {
        let defaults = testDefaults()
        await AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults).refreshSummary()
        let next = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(status: 503), cache: defaults)
        await next.refreshSummary()
        #expect(next.summary?.title == "Ada")
    }

    @Test func signingOutClearsTheCache() async throws {
        let defaults = testDefaults()
        let adapter = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults)
        await adapter.refreshSummary()
        await adapter.signOut()
        #expect(adapter.summary == nil)
        #expect(defaults.data(forKey: AnyRouterAccountAdapter.summaryCacheKey) == nil)
        #expect(AnyRouterAccountAdapter(auth: signedIn(), cache: defaults).summary == nil)
    }

    @Test func signingOutRemovesTheSavedPreviewPages() async throws {
        let previews = ArtifactPreviewCache(root: makeTempDirectory().appending(path: "ArtifactPreviews"))
        previews.store(Data("<p>private</p>".utf8), for: "k3Vx9TqLm2Ab7Zcd")
        let adapter = AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: testDefaults(), previews: previews)
        await adapter.signOut()
        #expect(previews.page(of: "k3Vx9TqLm2Ab7Zcd") == nil)
    }

    @Test func aRefusedKeyClearsTheCacheThroughTheSignedInChange() async throws {
        let defaults = testDefaults()
        let auth = signedIn()
        let previews = ArtifactPreviewCache(root: makeTempDirectory().appending(path: "ArtifactPreviews"))
        let adapter = AnyRouterAccountAdapter(auth: auth, loader: loader(), cache: defaults, previews: previews)
        auth.onSignedInChange = { if !$0 { adapter.forgetSignedInData() } }
        await adapter.refreshSummary()
        previews.store(Data("<p>private</p>".utf8), for: "k3Vx9TqLm2Ab7Zcd")
        await auth.handleUnauthorized()
        #expect(adapter.summary == nil)
        #expect(defaults.data(forKey: AnyRouterAccountAdapter.summaryCacheKey) == nil)
        #expect(previews.page(of: "k3Vx9TqLm2Ab7Zcd") == nil)
    }

    @Test func aSignedOutLaunchShowsNoCachedSummary() async throws {
        let defaults = testDefaults()
        await AnyRouterAccountAdapter(auth: signedIn(), loader: loader(), cache: defaults).refreshSummary()
        let signedOut = AnyRouterAuth(store: SpyTokenStore(tokens: [nil]))
        #expect(AnyRouterAccountAdapter(auth: signedOut, cache: defaults).summary == nil)
    }
}

/// The engine keeps the last catalog answer; the store shows it at the next launch.
@MainActor
struct CloudListCacheTests {
    private let file = makeTempDirectory().appending(path: "catalog")
    private let body = CatalogSample.list(CatalogSample.chat, CatalogSample.decision)

    private func launch(_ api: StubbedAPI, tokens: FakeTokens = FakeTokens("sk-ar-1")) -> ModelStore {
        let engine = AnyRouterEngine(tokens: tokens, config: api.config, session: api.session, catalog: ModelCatalogCache(file: file))
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: .apple))
        registry.register(engine)
        let store = ModelStore(registry: registry, defaults: testDefaults())
        store.catalogSource = engine
        store.showSavedCloudList()
        return store
    }

    private var up: StubbedAPI { StubbedAPI { [body] _ in StubRegistry.Reply(body: body) } }
    private var down: StubbedAPI { StubbedAPI { _ in StubRegistry.Reply(status: 503) } }

    @Test func theNextLaunchShowsTheLastCloudListBeforeAnyRefresh() async {
        await launch(up).refresh()
        let next = launch(down)
        #expect(await waitUntil { !next.models.isEmpty })
        #expect(next.models.map(\.wireID) == ["anyrouter/byok"])
        #expect(next.models(of: .decision).map(\.wireID) == ["anyrouter/decision"])
        #expect(!next.hasLoaded)
    }

    /// Offline, the request fails at once. Whoever waits for the refresh must still find the saved models.
    @Test func aFailedRefreshEndsWithTheSavedList() async {
        await launch(up).refresh()
        let next = launch(down)
        await next.refresh()
        #expect(next.models.map(\.id) == ["apple/foundation", "anyrouter/anyrouter/byok"])
        #expect(next.loadFailures[.anyrouter] != nil)
    }

    @Test func aFreshListIsNotReplacedByTheSavedOne() async {
        await launch(up).refresh()
        let fresh = CatalogSample.list(CatalogSample.decision)
        let next = launch(StubbedAPI { _ in StubRegistry.Reply(body: fresh) })
        await next.refresh()
        #expect(next.models.map(\.id) == ["apple/foundation"])
    }

    @Test func forgettingTheListClearsItNowAndOnTheNextLaunch() async {
        let store = launch(up)
        await store.refresh()
        store.forgetCloudList()
        #expect(store.models.map(\.id) == ["apple/foundation"])
        #expect(await waitUntil { !FileManager.default.fileExists(atPath: file.path) })
        let next = launch(down)
        await next.refresh()
        #expect(next.models.map(\.id) == ["apple/foundation"])
    }

    @Test func aSignOutBeforeTheSavedListIsReadKeepsItAway() async {
        await launch(up).refresh()
        let next = launch(down)
        next.forgetCloudList()
        await next.refresh()
        #expect(next.models.map(\.id) == ["apple/foundation"])
    }

    @Test func aStoreWithoutACatalogHasNothingToShow() async {
        let store = ModelStore(registry: ModelRegistry(), defaults: testDefaults())
        store.showSavedCloudList()
        await store.refresh()
        #expect(store.models.isEmpty)
    }

    @Test func theListOfAnEarlierBuildLeavesTheDefaults() {
        let defaults = testDefaults()
        defaults.set(Data("[]".utf8), forKey: "models.cloudListCache")
        _ = ModelStore(registry: ModelRegistry(), defaults: defaults)
        #expect(defaults.data(forKey: "models.cloudListCache") == nil)
    }
}

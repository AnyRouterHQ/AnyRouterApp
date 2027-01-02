import Foundation
import Testing

@testable import AnyRouter

final class ListingScript: @unchecked Sendable {
    private let lock = NSLock()
    private var failsRaw = false
    private var delayRaw: Duration = .zero
    var fails: Bool {
        get { lock.withLock { failsRaw } }
        set { lock.withLock { failsRaw = newValue } }
    }
    var delay: Duration {
        get { lock.withLock { delayRaw } }
        set { lock.withLock { delayRaw = newValue } }
    }
}

struct ScriptedListingEngine: ModelProvider {
    let source: ModelSource
    let models: [ModelDescriptor]
    let script: ListingScript

    func availableModels() async throws -> [ModelDescriptor] {
        if script.delay > .zero { try await Task.sleep(for: script.delay) }
        if script.fails { throw URLError(.timedOut) }
        return models
    }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            AsyncThrowingStream { $0.finish() }
        }
    }
}

final class FailureLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [String] = []
    func add(_ text: String) { lock.withLock { raw.append(text) } }
    var all: [String] { lock.withLock { raw } }
}

@MainActor
struct ModelStoreRefreshTests {
    private let cloud = testModel(id: "anyrouter/openai/gpt", source: .anyrouter)
    private let apple = testModel(id: "apple/foundation")

    private func make(
        cloudScript: ListingScript, log: FailureLog = FailureLog()
    ) -> ModelStore {
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: .apple, models: [apple]))
        registry.register(ScriptedListingEngine(source: .anyrouter, models: [cloud], script: cloudScript))
        return ModelStore(registry: registry, defaults: testDefaults(), onLoadFailure: { log.add("\($0.rawValue): \($1)") })
    }

    @Test func aFailedRefreshKeepsTheCloudModelsAndSaysWhy() async {
        let script = ListingScript()
        let store = make(cloudScript: script)
        await store.refresh()
        #expect(store.models.map(\.id) == ["apple/foundation", "anyrouter/openai/gpt"])
        #expect(store.loadFailures.isEmpty)

        script.fails = true
        await store.refresh()
        #expect(store.models.map(\.id) == ["apple/foundation", "anyrouter/openai/gpt"], "a failed refresh must not empty the list")
        #expect(store.loadFailures[.anyrouter] == URLError(.timedOut).localizedDescription)

        script.fails = false
        await store.refresh()
        #expect(store.loadFailures.isEmpty, "the reason goes away when the list loads again")
    }

    /// The catalog is megabytes, and a refresh runs on each return to the app.
    @Test func oneCatalogRequestFillsTheChatListAndTheOtherKinds() async {
        let requests = CatalogRequestCount()
        let data = CatalogSample.list(CatalogSample.chat, CatalogSample.decision, CatalogSample.image)
        let api = StubbedAPI { _ in
            requests.add()
            return StubRegistry.Reply(status: 200, body: data)
        }
        let engine = AnyRouterEngine(tokens: FakeTokens(nil), config: api.config, session: api.session)
        let registry = ModelRegistry()
        registry.register(engine)
        let store = ModelStore(registry: registry, defaults: testDefaults())
        store.catalogSource = engine
        await store.refresh()
        #expect(requests.value == 1)
        #expect(store.models.map(\.wireID) == ["anyrouter/byok"])
        #expect(store.models(of: .decision).map(\.wireID) == ["anyrouter/decision"])
        #expect(store.models(of: .image).map(\.wireID) == ["example/image-1"])
    }

    @Test func anAnswerWithoutChatModelsReplacesTheEarlierList() async {
        let registry = ModelRegistry()
        registry.register(ScriptedListingEngine(source: .anyrouter, models: [cloud], script: ListingScript()))
        let store = ModelStore(registry: registry, defaults: testDefaults())
        await store.refresh()
        registry.register(FakeKindsEngine(kinds: [.decision: [cloud]]))
        await store.refresh()
        #expect(store.models.isEmpty && store.models(of: .decision) == [cloud])
    }

    @Test func aFailedRefreshSaysWhyTheOtherKindsAreMissing() async {
        let script = ListingScript()
        let store = make(cloudScript: script)
        script.fails = true
        await store.refresh()
        #expect(store.kindLoadFailure == URLError(.timedOut).localizedDescription)
        script.fails = false
        await store.refresh()
        #expect(store.kindLoadFailure == nil)
    }

    @Test func theCloudListIsWrittenOnlyWhenItChangesAndAgainAfterSignOut() async {
        let defaults = testDefaults()
        let registry = ModelRegistry()
        registry.register(ScriptedListingEngine(source: .anyrouter, models: [cloud], script: ListingScript()))
        let store = ModelStore(registry: registry, defaults: defaults)
        await store.refresh()
        #expect(ModelStore(registry: registry, defaults: defaults).models == [cloud], "the next launch shows it at once")

        let mark = Data("mark".utf8)
        defaults.set(mark, forKey: ModelStore.cloudListKey)
        await store.refresh()
        #expect(defaults.data(forKey: ModelStore.cloudListKey) == mark, "the same list is not written again")

        store.forgetCloudList()
        #expect(defaults.data(forKey: ModelStore.cloudListKey) == nil)
        await store.refresh()
        #expect(ModelStore(registry: registry, defaults: defaults).models == [cloud])
    }

    @Test func aFirstLoadThatFailsLeavesNoCloudModelsAndTheReason() async {
        let script = ListingScript()
        script.fails = true
        let store = make(cloudScript: script)
        await store.refresh()
        #expect(store.models.map(\.id) == ["apple/foundation"])
        #expect(store.loadFailures[.anyrouter] != nil)
        #expect(store.hasLoaded)
    }

    @Test func aRefreshWaitingForTheCloudKeepsTheCloudModelsOnScreen() async {
        let script = ListingScript()
        let store = make(cloudScript: script)
        await store.refresh()

        script.delay = .milliseconds(400)
        let refreshing = Task { await store.refresh() }
        #expect(await waitUntil { store.isLoading })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.isLoading, "the cloud list is still on its way")
        #expect(store.models.contains { $0.id == cloud.id }, "the earlier cloud list stays until the new one lands")
        await refreshing.value
        #expect(store.models.count == 2)
    }

    @Test func aRefreshThatIsCancelledHalfWayDoesNotLoseTheCloudModels() async {
        let script = ListingScript()
        let store = make(cloudScript: script)
        await store.refresh()

        script.delay = .seconds(600)
        let refreshing = Task { await store.refresh() }
        #expect(await waitUntil { store.isLoading })
        try? await Task.sleep(for: .milliseconds(50))
        refreshing.cancel()
        await refreshing.value
        #expect(store.models.contains { $0.id == cloud.id })
    }

    @Test func eachNewFailureMessageIsReportedOnce() async {
        let script = ListingScript()
        let log = FailureLog()
        let store = make(cloudScript: script, log: log)
        script.fails = true
        await store.refresh()
        await store.refresh()
        #expect(log.all == ["anyrouter: \(URLError(.timedOut).localizedDescription)"])
    }

    @Test func theEmptyStateTellsALoadFromAFailureFromAListWithNothingUsable() {
        let locked = testModel(id: "anyrouter/openai/gpt", source: .anyrouter, installed: false)
        #expect(CloudEmptyReason.reason(models: [], failure: "x", isLoading: true) == .loading)
        #expect(CloudEmptyReason.reason(models: [], failure: "Timed out", isLoading: false) == .failed("Timed out"))
        #expect(CloudEmptyReason.reason(models: [locked], failure: nil, isLoading: false) == .nothingUsable(count: 1))
        #expect(CloudEmptyReason.reason(models: [apple], failure: nil, isLoading: false) == .none)
    }
}

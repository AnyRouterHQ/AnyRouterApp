import Foundation
import Testing
@testable import AnyRouter

struct FakeEngine: ModelProvider {
    let source: ModelSource
    var models: [ModelDescriptor] = []
    var fails = false
    var delay: Duration = .zero

    func availableModels() async throws -> [ModelDescriptor] {
        if delay > .zero { try await Task.sleep(for: delay) }
        if fails { throw URLError(.notConnectedToInternet) }
        return models
    }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            AsyncThrowingStream { c in
                c.yield(.text("hi from \(source.rawValue)"))
                c.yield(.finish(reason: "stop"))
                c.finish()
            }
        }
    }
}

struct FakeKindsEngine: ModelProvider {
    let kinds: [ModelKind: [ModelDescriptor]]
    var source: ModelSource { .anyrouter }

    func availableModels() async throws -> [ModelDescriptor] { [] }
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] { kinds }
    func model(for model: ModelDescriptor) -> any ChatModel { FakeEngine(source: .anyrouter).model(for: model) }
}

func descriptor(_ id: String, _ source: ModelSource) -> ModelDescriptor {
    ModelDescriptor(id: id, source: source, displayName: id, contextLength: nil,
                    capabilities: [.chat], sizeBytes: nil, isInstalled: true)
}

@MainActor
struct ModelRegistryTests {
    @Test func routesModelToEngineOfSameSource() async throws {
        let registry = ModelRegistry()
        registry.register(FakeEngine(source: .apple))
        registry.register(FakeEngine(source: .anyrouter))
        var text = ""
        for try await part in registry.model(for: descriptor("anyrouter/x/y", .anyrouter)).stream(ModelRequest(prompt: ModelPrompt(messages: []))) {
            if case .text(let piece) = part { text += piece }
        }
        #expect(text == "hi from anyrouter")
    }

    @Test func aRefusedModelSendsNothingAndSaysWhy() async throws {
        let registry = ModelRegistry()
        registry.register(FakeEngine(source: .apple))
        registry.register(FakeEngine(source: .anyrouter))
        registry.refusal = { $0.source == .anyrouter ? URLError(.dataNotAllowed) : nil }
        let request = ModelRequest(prompt: ModelPrompt(messages: []))
        await #expect(throws: URLError(.dataNotAllowed)) { try await registry.model(for: descriptor("anyrouter/x", .anyrouter)).text(for: request) }
        #expect(try await registry.model(for: descriptor("apple/x", .apple)).text(for: request) == "hi from apple")
    }

    @Test func listingsGrowAsEnginesAnswerSoAFastEngineIsNotHeldBackBySlowOne() async {
        let registry = ModelRegistry()
        registry.register(FakeEngine(source: .anyrouter, models: [descriptor("anyrouter/slow", .anyrouter)], delay: .milliseconds(200)))
        registry.register(FakeEngine(source: .apple, models: [descriptor("apple/fast", .apple)]))
        var listings: [[String]] = []
        for await listing in registry.modelListings() { listings.append(listing.models.map(\.id)) }
        #expect(listings == [["apple/fast"], ["anyrouter/slow", "apple/fast"]])
    }

    @Test func aFailingEngineIsReportedWithItsReasonInsteadOfBeingHidden() async {
        let registry = ModelRegistry()
        registry.register(FakeEngine(source: .apple, models: [descriptor("apple/foundation", .apple)]))
        registry.register(FakeEngine(source: .anyrouter, fails: true))
        var last: ModelListing?
        for await listing in registry.modelListings() { last = listing }
        #expect(last?.models.map(\.id) == ["apple/foundation"])
        #expect(last?.failures[.anyrouter] == URLError(.notConnectedToInternet).localizedDescription)
        #expect(last?.failures[.apple] == nil)
    }

    @Test func anEngineThatNeverAnswersTimesOutAndTheStreamStillEnds() async {
        let registry = ModelRegistry(listTimeout: .milliseconds(100))
        registry.register(FakeEngine(source: .apple, models: [descriptor("apple/foundation", .apple)]))
        registry.register(FakeEngine(source: .anyrouter, models: [descriptor("anyrouter/a/b", .anyrouter)], delay: .seconds(600)))
        var listings: [ModelListing] = []
        for await listing in registry.modelListings() { listings.append(listing) }
        #expect(listings.count == 2)
        #expect(listings[0].failures.isEmpty)
        #expect(listings[1].models.map(\.id) == ["apple/foundation"])
        #expect(listings[1].failures[.anyrouter] == "The model list did not load in time.")
    }

    @Test func noEnginesMeansNoListings() async {
        var count = 0
        for await _ in ModelRegistry().modelListings() { count += 1 }
        #expect(count == 0)
    }

    @Test func registeringSameSourceReplacesEngine() async {
        let registry = ModelRegistry()
        registry.register(FakeEngine(source: .mlx, models: [descriptor("mlx/old", .mlx)]))
        registry.register(FakeEngine(source: .mlx, models: [descriptor("mlx/new", .mlx)]))
        var last: ModelListing?
        for await listing in registry.modelListings() { last = listing }
        #expect(last?.models.map(\.id) == ["mlx/new"])
    }

    @Test func anEngineWithOtherKindsListsThemApartFromTheChatModels() async {
        let registry = ModelRegistry()
        registry.register(FakeKindsEngine(kinds: [.decision: [descriptor("anyrouter/d", .anyrouter)]]))
        var last: ModelListing?
        for await listing in registry.modelListings() { last = listing }
        #expect(last?.models.isEmpty == true, "the chat never offers another kind")
        #expect(last?.lists[.anyrouter]?[.decision]?.map(\.id) == ["anyrouter/d"])
    }

    @Test func missingEngineFailsStreamInsteadOfCrashing() async {
        let registry = ModelRegistry()
        let model = descriptor("gguf/r/f", .gguf)
        let stream = registry.model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: [])))
        await #expect(throws: EngineNotRegisteredError.self) {
            for try await _ in stream {}
        }
    }

    @Test func streamDeliversDeltasInOrder() async throws {
        let model = descriptor("apple/foundation", .apple)
        var out: [ModelPart] = []
        for try await d in FakeEngine(source: .apple).model(for: model).stream(ModelRequest(prompt: ModelPrompt(messages: []))) {
            out.append(d)
        }
        #expect(out == [.text("hi from apple"), .finish(reason: "stop")])
    }
}

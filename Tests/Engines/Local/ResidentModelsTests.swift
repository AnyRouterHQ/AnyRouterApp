import Foundation
import Testing
@testable import AnyRouter

private struct FakeWeights: Sendable, Equatable { var name: String }
private struct OtherWeights: Sendable, Equatable { var name: String }
private struct LoadFailure: Error {}

/// Counts loads and can hold one back until the test lets it go.
private final class Loader: @unchecked Sendable {
    private let lock = NSLock()
    private var loads = 0
    private let started: AsyncStream<Void>.Continuation
    let startedEvents: AsyncStream<Void>
    private let proceed: AsyncStream<Void>.Continuation
    private let proceedEvents: AsyncStream<Void>
    private let holdsBack: Bool

    init(holdsBack: Bool = false) {
        let starts = AsyncStream<Void>.makeStream()
        startedEvents = starts.stream
        started = starts.continuation
        let proceeds = AsyncStream<Void>.makeStream()
        proceedEvents = proceeds.stream
        proceed = proceeds.continuation
        self.holdsBack = holdsBack
    }

    var count: Int { lock.withLock { loads } }

    /// Waits until a load has begun.
    func waitForStart() async {
        for await _ in startedEvents { return }
    }

    func letLoadFinish() { proceed.yield() }

    func load(_ name: String, failing: Bool = false) async throws -> FakeWeights {
        lock.withLock { loads += 1 }
        started.yield()
        if holdsBack { for await _ in proceedEvents { break } }
        if failing { throw LoadFailure() }
        return FakeWeights(name: name)
    }
}

/// The cache of loaded weights that both local engines share. One test for each rule of
/// formal/LocalModelLifecycle.tla that the cache carries.
struct ResidentModelsTests {
    private func weights(
        _ models: ResidentModels, _ name: String, installedAt: Date? = nil, using loader: Loader
    ) async throws -> FakeWeights {
        try await models.weights(
            FakeWeights.self, at: "/models/\(name)", id: name, installedAt: installedAt, source: .gguf
        ) { try await loader.load(name) }
    }

    @Test func aSecondRequestForTheSameModelReusesTheWeights() async throws {
        let models = ResidentModels()
        let loader = Loader()
        _ = try await weights(models, "a", using: loader)
        let again = try await weights(models, "a", using: loader)
        #expect(again == FakeWeights(name: "a"))
        #expect(loader.count == 1)
        #expect(await models.loadedID == "a")
    }

    @Test func aDownloadToTheSamePathReplacesTheWeights() async throws {
        let models = ResidentModels()
        let loader = Loader()
        _ = try await weights(models, "a", installedAt: Date(timeIntervalSince1970: 1), using: loader)
        _ = try await weights(models, "a", installedAt: Date(timeIntervalSince1970: 2), using: loader)
        #expect(loader.count == 2)
    }

    @Test func loadingAnotherModelFreesTheFirstEvenFromTheOtherEngine() async throws {
        let models = ResidentModels()
        let loader = Loader()
        _ = try await weights(models, "a", using: loader)
        let other = try await models.weights(
            OtherWeights.self, at: "/mlx/b", id: "b", source: .mlx
        ) { OtherWeights(name: "b") }
        #expect(other == OtherWeights(name: "b"))
        #expect(await models.loadedID == "b", "one loaded model for every local engine")
    }

    @Test func aRequestDuringALoadJoinsItInsteadOfLoadingTwice() async throws {
        let models = ResidentModels()
        let loader = Loader(holdsBack: true)
        let first = Task { try await weights(models, "a", using: loader) }
        await loader.waitForStart()
        let second = Task { try await weights(models, "a", using: loader) }
        loader.letLoadFinish()
        let one = try await first.value
        let two = try await second.value
        #expect(one == FakeWeights(name: "a"))
        #expect(two == FakeWeights(name: "a"))
        #expect(loader.count == 1)
    }

    @Test func anUnloadDuringALoadMeansTheWeightsAreNotKept() async throws {
        let models = ResidentModels()
        let loader = Loader(holdsBack: true)
        let call = Task { try await weights(models, "a", using: loader) }
        await loader.waitForStart()
        await models.unload() // a memory warning while the model loads
        loader.letLoadFinish()
        let got = try await call.value
        #expect(got == FakeWeights(name: "a"), "the chat that asked still gets its model")
        #expect(await models.loadedID == nil, "but nothing keeps it once the chat is over")
    }

    @Test func deletingAModelDuringItsLoadMeansTheWeightsAreNotKept() async throws {
        let models = ResidentModels()
        let loader = Loader(holdsBack: true)
        let call = Task { try await weights(models, "a", using: loader) }
        await loader.waitForStart()
        await models.unload(ifID: "a")
        loader.letLoadFinish()
        _ = try await call.value
        #expect(await models.loadedID == nil)
    }

    @Test func deletingAnotherModelDuringALoadKeepsTheLoad() async throws {
        let models = ResidentModels()
        let loader = Loader(holdsBack: true)
        let call = Task { try await weights(models, "a", using: loader) }
        await loader.waitForStart()
        await models.unload(ifID: "b")
        loader.letLoadFinish()
        _ = try await call.value
        #expect(await models.loadedID == "a")
    }

    @Test func aFailedLoadLeavesNothingBehindAndCanBeTriedAgain() async throws {
        let models = ResidentModels()
        let loader = Loader()
        await #expect(throws: LoadFailure.self) {
            try await models.weights(FakeWeights.self, at: "/models/a", id: "a", source: .gguf) {
                try await loader.load("a", failing: true)
            }
        }
        #expect(await models.loadedID == nil)
        _ = try await weights(models, "a", using: loader)
        #expect(await models.loadedID == "a")
        #expect(loader.count == 2)
    }
}

/// Agent v2 U11: a loaded GGUF model keeps its llama.cpp context between replies. The context belongs to the weights, so
/// each way the weights are freed frees it too: the memory warning and the background unload (both call `unload()`), a
/// delete, and another model loading.
struct KeptContextLifetimeTests {
    enum Free: Sendable, CaseIterable {
        case unload, delete, otherModel
    }

    private struct NotLoadedAgain: Error {}

    @Test(.timeLimit(.minutes(2)), arguments: Free.allCases)
    func freeingTheWeightsFreesTheKeptContext(_ free: Free) async throws {
        let storage = LocalModelStorage(root: makeTempDirectory())
        try installTinyLlama(in: storage)
        let entry = tinyLlamaEntry()
        let residency = LocalResidency()
        let engine = GGUFEngine(storage: storage, catalog: emptyCatalogService(), residency: residency)
        var params = GenerationParams()
        params.temperature = 0
        params.maxTokens = 4
        let request = ModelRequest(prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "Hi")]), settings: params)
        for try await _ in engine.model(for: entry.descriptor(isInstalled: true)).stream(request) {}

        // The weights the cache holds now. A miss would call the load, which fails.
        let manifest = try #require(storage.readManifest(entryID: entry.id))
        weak var weights = try await residency.models.weights(
            LlamaModel.self, at: storage.fileURL(forEntryID: entry.id, path: "stories260K.gguf").path, id: entry.id,
            installedAt: manifest.completedAt, source: .gguf
        ) { throw NotLoadedAgain() }
        #expect(weights != nil)

        switch free {
        case .unload: await engine.unload()
        case .delete: await engine.unload(modelID: entry.id)
        case .otherModel: _ = try await residency.models.weights(String.self, at: "/mlx/other", id: "other", source: .mlx) { "other" }
        }
        // The reply's task lets go of the model just after its stream ends.
        for _ in 0..<200 where weights != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(weights == nil, "nothing holds the model, so its deinit freed the context")
    }
}

/// Agent v2 U14: what an engine keeps beside the loaded weights (an MLX chat session) lives and dies with them.
struct KeptWithWeightsTests {
    private struct Session: Sendable, Equatable { var chat: String }

    private func loaded(_ models: ResidentModels, _ name: String = "a") async throws {
        _ = try await models.weights(FakeWeights.self, at: "/models/\(name)", id: name, source: .mlx) { FakeWeights(name: name) }
    }

    @Test func aKeptValueComesBackOnceAndLeavesItsPlaceWhileTheTurnRuns() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(Session(chat: "one"), forID: "a")
        #expect(await models.takeKept(Session.self) == Session(chat: "one"))
        #expect(await models.takeKept(Session.self) == nil, "taking it clears the place: a turn that fails keeps nothing")
    }

    @Test func aSecondRequestForTheSameWeightsKeepsWhatWasKept() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(Session(chat: "one"), forID: "a")
        try await loaded(models)
        #expect(await models.takeKept(Session.self) == Session(chat: "one"))
    }

    @Test func aMemoryWarningOrAnUnloadDropsIt() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(Session(chat: "one"), forID: "a")
        await models.unload()
        try await loaded(models)
        #expect(await models.takeKept(Session.self) == nil, "the model came back without the session")
    }

    @Test func deletingTheModelDropsItAndDeletingAnotherKeepsIt() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(Session(chat: "one"), forID: "a")
        await models.unload(ifID: "b")
        #expect(await models.takeKept(Session.self) == Session(chat: "one"))
        await models.keep(Session(chat: "one"), forID: "a")
        await models.unload(ifID: "a")
        try await loaded(models)
        #expect(await models.takeKept(Session.self) == nil)
    }

    @Test func loadingAnotherModelOrANewDownloadDropsIt() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(Session(chat: "one"), forID: "a")
        try await loaded(models, "b")
        #expect(await models.takeKept(Session.self) == nil, "a model change drops it")
        await models.keep(Session(chat: "two"), forID: "b")
        _ = try await models.weights(
            FakeWeights.self, at: "/models/b", id: "b", installedAt: Date(timeIntervalSince1970: 5), source: .mlx
        ) { FakeWeights(name: "b") }
        #expect(await models.takeKept(Session.self) == nil, "so does a download to the same place")
    }

    @Test func aTurnThatEndsAfterAnUnloadCannotKeepItsSessionAgain() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.unload() // a memory warning while the turn ran
        await models.keep(Session(chat: "one"), forID: "a")
        try await loaded(models)
        #expect(await models.takeKept(Session.self) == nil)
        await models.keep(Session(chat: "one"), forID: "b")
        #expect(await models.takeKept(Session.self) == nil, "nor for weights that are not the loaded ones")
    }

    @Test func aValueOfAnotherTypeIsNotTaken() async throws {
        let models = ResidentModels()
        try await loaded(models)
        await models.keep(FakeWeights(name: "x"), forID: "a")
        #expect(await models.takeKept(Session.self) == nil)
    }
}

/// A model file is mapped whole, so the next load needs the address space the last model held. Its weights and what was
/// kept beside them (the GGUF context lives in the weights, the MLX session sits in `kept` and holds them) are gone before
/// the next load opens its file, whichever engine that load belongs to.
struct LoadOrderTests {
    enum Next: Sendable, CaseIterable {
        case sameEngine, otherEngine
    }

    private final class Names: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []
        func add(_ name: String) { lock.withLock { names.append(name) } }
        var all: [String] { lock.withLock { names } }
    }

    private final class Weights: Sendable {
        let name: String
        let freed: Names
        init(name: String, freed: Names) {
            self.name = name
            self.freed = freed
        }
        deinit { freed.add(name) }
    }

    private struct Session: Sendable { let weights: Weights }

    private func loadAndKeep(_ name: String, in residency: LocalResidency, freed: Names) async throws {
        let weights = try await residency.models.weights(Weights.self, at: "/models/\(name)", id: name, source: .gguf) {
            Weights(name: name, freed: freed)
        }
        await residency.models.keep(Session(weights: weights), forID: name)
    }

    @Test(arguments: Next.allCases)
    func theLastModelAndWhatWasKeptAreFreedBeforeTheNextFileOpens(_ next: Next) async throws {
        let residency = LocalResidency()
        let freed = Names()
        try await loadAndKeep("a", in: residency, freed: freed)
        #expect(freed.all.isEmpty, "the session keeps the weights alive between turns")
        let freedAtLoad = Names()
        switch next {
        case .sameEngine:
            _ = try await residency.models.weights(Weights.self, at: "/models/b", id: "b", source: .gguf) {
                freed.all.forEach(freedAtLoad.add)
                return Weights(name: "b", freed: freed)
            }
        case .otherEngine:
            _ = try await residency.models.weights(String.self, at: "/mlx/b", id: "b", source: .mlx) {
                freed.all.forEach(freedAtLoad.add)
                return "b"
            }
        }
        #expect(freedAtLoad.all == ["a"], "model a and its session were freed before model b's file opened")
    }
}

struct GenerationGateTests {
    @Test func releaseHandsTheGateToTheNextWaiterWithoutFreeingIt() async {
        let gate = GenerationGate()
        await gate.acquire()
        let waiter = Task { await gate.acquire() }
        while await gate.waitingCount == 0 { await Task.yield() }
        await gate.release()
        await waiter.value
        #expect(await !gate.tryAcquire(), "the waiter holds the gate; a warm-up must not take it")
        await gate.release()
        #expect(await gate.tryAcquire(), "free once the last holder is done")
    }
}

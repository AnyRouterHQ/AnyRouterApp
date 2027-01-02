import Foundation
import Observation

/// What the engines asked so far have answered. Each engine's own list is kept apart, so a caller can lay a
/// new answer over an earlier one without losing the models of an engine that has not answered yet.
struct ModelListing: Sendable {
    var order: [ModelSource]
    var lists: [ModelSource: [ModelKind: [ModelDescriptor]]] = [:]
    var failures: [ModelSource: String] = [:]

    var models: [ModelDescriptor] { order.flatMap { lists[$0]?[.chat] ?? [] } }
}

struct ListingTimedOut: LocalizedError {
    var errorDescription: String? { "The model list did not load in time." }
}

@MainActor @Observable
final class ModelRegistry {
    private var engines: [any ModelProvider] = []
    /// How long one engine may take to list its models. A cloud list that hangs must not hold the picker forever.
    private let listTimeout: Duration
    /// Why this model may not get a request now. The app answers for models that the person has not agreed to send to
    /// (`CloudNotAllowed`). Every request takes its model from `model(for:)`, so none can skip it.
    @ObservationIgnored var refusal: @MainActor (ModelDescriptor) -> (any Error)? = { _ in nil }

    init(listTimeout: Duration = .seconds(20)) {
        self.listTimeout = listTimeout
    }

    func register(_ engine: any ModelProvider) {
        engines.removeAll { $0.source == engine.source }
        engines.append(engine)
    }

    private struct Answer: Sendable {
        let index: Int
        let result: Result<[ModelKind: [ModelDescriptor]], any Error>
    }

    /// The model list as it grows: one value each time an engine answers, always every answer so far. Engines are
    /// asked at the same time, so a slow cloud listing never holds back the on-device models. An engine that throws
    /// or runs past the limit is recorded in `failures`, not hidden. The stream ends when every engine has answered.
    func modelListings() -> AsyncStream<ModelListing> {
        let snapshot = engines
        let limit = listTimeout
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: Answer.self) { group in
                    for (index, engine) in snapshot.enumerated() {
                        group.addTask {
                            do { return Answer(index: index, result: .success(try await engine.modelsByKind())) } catch {
                                return Answer(index: index, result: .failure(error))
                            }
                        }
                        group.addTask {
                            try? await Task.sleep(for: limit)
                            return Answer(index: index, result: .failure(ListingTimedOut()))
                        }
                    }
                    var listing = ModelListing(order: snapshot.map(\.source))
                    var settled: Set<Int> = []
                    for await answer in group {
                        // The first answer for an engine counts; its timer or a late reply is ignored.
                        guard settled.insert(answer.index).inserted else { continue }
                        let source = snapshot[answer.index].source
                        switch answer.result {
                        case .success(let models): listing.lists[source] = models
                        case .failure(let error): listing.failures[source] = error.localizedDescription
                        }
                        continuation.yield(listing)
                        if settled.count == snapshot.count {
                            // Finish now: an engine that ignores cancellation must not keep the caller waiting.
                            continuation.finish()
                            group.cancelAll()
                            break
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The model from its source's engine. When it is refused, or no engine is registered, the returned model fails its
    /// stream and sends nothing.
    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        if let error = refusal(descriptor) { return FailingModel(descriptor: descriptor, error: error) }
        return engines.first { $0.source == descriptor.source }?.model(for: descriptor)
            ?? FailingModel(descriptor: descriptor, error: EngineNotRegisteredError(source: descriptor.source))
    }
}

struct EngineNotRegisteredError: Error, LocalizedError {
    let source: ModelSource
    var errorDescription: String? { "No engine registered for \(source.rawValue)." }
}

private struct FailingModel: ChatModel {
    let descriptor: ModelDescriptor
    let error: any Error

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }
}

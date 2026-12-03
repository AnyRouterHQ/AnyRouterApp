import Foundation

/// What the Decisions screen needs from AnyRouter. The adapter wraps the AnyRouter engine.
protocol DecisionsService: Sendable {
    func run(_ request: DecisionRequest) async throws -> DecisionResult
}

struct AnyRouterDecisionsAdapter: DecisionsService {
    let engine: AnyRouterEngine

    func run(_ request: DecisionRequest) async throws -> DecisionResult { try await engine.runDecision(request) }
}

/// The cloud catalog's models by kind, from one request. `ModelStore` lists every kind but chat from it.
protocol ModelCatalogSource: Sendable {
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]]
}

extension AnyRouterEngine: ModelCatalogSource {}

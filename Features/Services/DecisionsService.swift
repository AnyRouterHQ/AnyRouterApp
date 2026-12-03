import Foundation

protocol DecisionsService: Sendable {
    func run(_ request: DecisionRequest) async throws -> DecisionResult
}

struct AnyRouterDecisionsAdapter: DecisionsService {
    let engine: AnyRouterEngine

    func run(_ request: DecisionRequest) async throws -> DecisionResult { try await engine.runDecision(request) }
}

protocol ModelCatalogSource: Sendable {
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]]
}

extension AnyRouterEngine: ModelCatalogSource {}

import Foundation

protocol DecisionsService: Sendable {
    func run(_ request: DecisionRequest) async throws -> DecisionResult
    /// Why nothing may be sent now, so the `decide` tool can say so before it asks for approval.
    func refusal() async -> CloudNotAllowed?
}

extension DecisionsService {
    func refusal() async -> CloudNotAllowed? { nil }
}

/// The only way the app reaches the decision models. A decision sends the person's text to AnyRouter, so it waits for the
/// same yes as a message to a cloud model (`CloudConsentLogic`).
struct ConsentedDecisions: DecisionsService {
    let base: any DecisionsService
    let settings: AppSettings

    func refusal() async -> CloudNotAllowed? {
        await settings.cloudSharingAccepted ? nil : CloudNotAllowed(receiver: .anyRouter)
    }

    func run(_ request: DecisionRequest) async throws -> DecisionResult {
        if let refusal = await refusal() { throw refusal }
        return try await base.run(request)
    }
}

struct AnyRouterDecisionsAdapter: DecisionsService {
    let engine: AnyRouterEngine

    func run(_ request: DecisionRequest) async throws -> DecisionResult { try await engine.runDecision(request) }
}

protocol ModelCatalogSource: Sendable {
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]]
    /// The lists of the last answer, from the device. Nil when none is kept.
    func savedModelsByKind() async -> [ModelKind: [ModelDescriptor]]?
    func forgetSavedModels() async
}

extension ModelCatalogSource {
    func savedModelsByKind() async -> [ModelKind: [ModelDescriptor]]? { nil }
    func forgetSavedModels() async {}
}

extension AnyRouterEngine: ModelCatalogSource {}

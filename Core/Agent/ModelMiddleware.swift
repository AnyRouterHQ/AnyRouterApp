import Foundation

/// Changes each request before a model reads it (PLAN D35). `ChatModel.using(_:)` puts one in front of a model.
protocol ModelMiddleware: Sendable {
    func prepare(_ request: ModelRequest, for model: ModelDescriptor) -> ModelRequest
}

extension ChatModel {
    /// This model with every request, each round of a run included, going through `middleware` first.
    func using(_ middleware: any ModelMiddleware) -> any ChatModel {
        MiddlewareModel(base: self, middleware: middleware)
    }
}

/// A model whose requests go through a middleware. To the `Agent` it reads as the model it wraps.
private struct MiddlewareModel: ChatModel {
    let base: any ChatModel
    let middleware: any ModelMiddleware

    var descriptor: ModelDescriptor { base.descriptor }
    var traits: ModelTraits { base.traits }

    func countTokens(_ request: ModelRequest) -> Int { base.countTokens(request) }
    func prewarm(chat: UUID) async { await base.prewarm(chat: chat) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        base.stream(middleware.prepare(request, for: descriptor))
    }
}

import Foundation

protocol ModelMiddleware: Sendable {
    func prepare(_ request: ModelRequest, for model: ModelDescriptor) -> ModelRequest
}

extension ChatModel {
    func using(_ middleware: any ModelMiddleware) -> any ChatModel {
        MiddlewareModel(base: self, middleware: middleware)
    }
}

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

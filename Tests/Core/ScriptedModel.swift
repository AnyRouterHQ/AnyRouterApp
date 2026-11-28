import Foundation
@testable import AnyRouter

/// The model every test engine hands out: its reply is the closure the engine gives it.
struct ScriptedModel: ChatModel {
    let descriptor: ModelDescriptor
    let reply: @Sendable (ModelRequest) -> AsyncThrowingStream<ModelPart, Error>

    init(_ descriptor: ModelDescriptor, reply: @escaping @Sendable (ModelRequest) -> AsyncThrowingStream<ModelPart, Error>) {
        self.descriptor = descriptor
        self.reply = reply
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        reply(request)
    }
}

import Foundation
@testable import AnyRouter

/// The model every test engine hands out: its reply is the closure the engine gives it. By default it is asked once and
/// what it streams is passed on, tool calls and results included, as Apple's model runs its own tools; a model on the
/// app's loop passes loop traits.
struct ScriptedModel: ChatModel {
    let descriptor: ModelDescriptor
    let traits: ModelTraits
    let reply: @Sendable (ModelRequest) -> AsyncThrowingStream<ModelPart, Error>

    init(
        _ descriptor: ModelDescriptor, traits: ModelTraits = ModelTraits(runsTools: true),
        reply: @escaping @Sendable (ModelRequest) -> AsyncThrowingStream<ModelPart, Error>
    ) {
        self.descriptor = descriptor
        self.traits = traits
        self.reply = reply
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        reply(request)
    }
}

extension ModelRequest {
    /// The rounds of the run this request carries: the replies after the question (agent v2 K2a).
    var runRounds: [AgentRound] {
        let start = prompt.messages.lastIndex { $0.role == .user }.map { $0 + 1 } ?? 0
        return prompt.messages[start...].flatMap { $0.toolRounds ?? [] }
    }

    /// Whether this round may call tools.
    var toolsOn: Bool { toolChoice == .auto }
}

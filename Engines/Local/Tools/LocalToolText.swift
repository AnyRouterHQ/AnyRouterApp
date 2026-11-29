import Foundation

/// The tool text of a model on this device (agent v2 K2b). llama.cpp and MLX only generate text, so their models write the
/// tools into the system prompt in the family's `LocalToolFormat` and read the calls out of the streamed text with
/// `LocalToolParser`. The `Agent` runs one generation a round, up to `maxRounds` generations. Earlier rounds go back as
/// the model's own text and a user message with the results. With tools off the tool text stays and there is no format, so
/// a call the model still writes is shown, not run. A model counts as tool-capable only when `isEnabled` says so and its
/// family has a `LocalToolFormat`.
struct LocalToolText: Sendable {
    /// Most generations one reply may take. The last one is asked to answer without tools.
    static let maxRounds = 4
    /// The tail of the last round, when the tools stay listed but no more calls are run.
    static let answerNow = "Answer now without tools."

    let descriptor: ModelDescriptor
    /// The person's switch for tools on this device's models. Read each time models are listed and on each round of a reply.
    let isEnabled: @Sendable () -> Bool
    let makeID: @Sendable () -> String

    /// `models` with `.tools` added to each whose family has a tool format, when the switch is on.
    static func listed(_ models: [ModelDescriptor], enabled: Bool) -> [ModelDescriptor] {
        guard enabled else { return models }
        return models.map { model in
            guard LocalToolFormat.detect(for: model) != nil else { return model }
            var withTools = model
            withTools.capabilities.insert(.tools)
            return withTools
        }
    }

    /// What the device runs, less room for the answer (agent design 3.4). The last round is asked to answer.
    var traits: ModelTraits {
        ModelTraits(
            budget: ContextBudget(window: CompactionLogic.window(for: descriptor) ?? 4096, onDevice: true),
            maxToolRounds: Self.maxRounds - 1)
    }

    func countTokens(_ request: ModelRequest) -> Int {
        let sent = (format(for: request).map { withTools(request, format: $0) } ?? plain(request)).prompt
        return sent.messages.reduce(sent.system.map(TokenCountLogic.estimate) ?? 0) {
            $0 + TokenCountLogic.estimate($1.content) + PromptAssembler.perMessageTokens
        }
    }

    /// One round: `generate` writes the text for the request this builds, and what it writes is read back as parts. A
    /// request without tools goes to `generate` as it is, with each earlier run written in the family's format.
    func stream(
        _ request: ModelRequest, generate: @escaping @Sendable (ModelRequest) -> AsyncThrowingStream<ModelPart, Error>
    ) -> AsyncThrowingStream<ModelPart, Error> {
        guard let tools = format(for: request) else { return generate(plain(request)) }
        let sent = withTools(request, format: tools)
        let makeID = self.makeID
        let parsing: LocalToolFormat? = request.toolChoice == .auto ? tools : nil
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var parser = LocalToolParser(format: parsing)
                    var raw = ""
                    var finishReason: String?
                    for try await delta in generate(sent) {
                        switch delta {
                        case .text(let piece):
                            raw += piece
                            let shown = parser.feed(piece)
                            if !shown.isEmpty { continuation.yield(.text(shown)) }
                        case .reasoning, .usage, .metadata: continuation.yield(delta)
                        case .finish(let reason): finishReason = reason
                        case .toolCall, .toolResult, .wrote: break
                        }
                    }
                    let end = parser.finish()
                    if !end.text.isEmpty { continuation.yield(.text(end.text)) }
                    continuation.yield(.wrote(raw))
                    for call in end.calls {
                        continuation.yield(.toolCall(ToolCall(id: makeID(), name: call.name, argumentsJSON: call.argumentsJSON)))
                    }
                    continuation.yield(.finish(reason: finishReason ?? "stop"))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// `messages` with each reply sent with its run (agent v2 U5b) written out as the run sent it, in the model's tool
    /// format. A model without a format never ran tools here, so its messages pass as they are.
    static func rendered(_ messages: [ModelMessage], for model: ModelDescriptor) -> [ModelMessage] {
        guard let format = LocalToolFormat.detect(for: model) else { return messages }
        return rendered(messages, format: format)
    }

    /// A round as the model reads it: what it wrote, calls included, then the results as the user's next message.
    static func rendered(_ round: AgentRound, format: LocalToolFormat) -> [ModelMessage] {
        [ModelMessage(role: .assistant, content: round.text),
         ModelMessage(role: .user, content: format.resultMessage(round.results.map { ($0.name, ToolRunScope.modelText(for: $0)) }))]
    }

    /// The history with each reply sent with its run (agent v2 U5b) as its rounds, then its answer, so the turn after a
    /// tool run starts with the run's last request. The rounds of the run going on are such replies too.
    static func rendered(_ messages: [ModelMessage], format: LocalToolFormat) -> [ModelMessage] {
        messages.flatMap { message -> [ModelMessage] in
            guard let rounds = message.toolRounds else { return [message] }
            return rounds.flatMap { round -> [ModelMessage] in
                if !round.calls.isEmpty { return rendered(round, format: format) }
                return round.text.isEmpty ? [] : [ModelMessage(id: message.id, role: .assistant, content: round.text, createdAt: message.createdAt)]
            }
        }
    }

    /// The family's tool format, when the request lists tools and tools are on for this device's models.
    private func format(for request: ModelRequest) -> LocalToolFormat? {
        guard !request.tools.isEmpty, isEnabled() else { return nil }
        return LocalToolFormat.detect(for: descriptor)
    }

    /// A request without tools goes to the model as it is, with each earlier run written in the family's format.
    private func plain(_ request: ModelRequest) -> ModelRequest {
        ModelRequest(
            prompt: ModelPrompt(system: request.prompt.system, messages: Self.rendered(request.prompt.messages, for: descriptor)),
            settings: request.settings, sessionID: request.sessionID)
    }

    /// The request of a round with tools.
    private func withTools(_ request: ModelRequest, format: LocalToolFormat) -> ModelRequest {
        var params = request.settings
        // The turn's photos stay images in every round: a round's results arrive as a user message without them.
        params.imagesFrom = params.imagesFrom ?? request.prompt.messages.last(where: { $0.role == .user })?.id
        // The tool text stays in every round, the last one too, so the start of the prompt never changes inside a run
        // and a kept cache stays valid (agent v2 U9). The last round is told at its tail to answer.
        let system = [request.prompt.system, format.instructions(for: request.tools)].compactMap { $0 }.joined(separator: "\n\n")
        var sent = Self.rendered(request.prompt.messages, format: format)
        if request.toolChoice != .auto {
            if let last = sent.indices.last, sent[last].role == .user {
                sent[last].content += "\n\n" + Self.answerNow
            } else {
                sent.append(ModelMessage(role: .user, content: Self.answerNow))
            }
        }
        return ModelRequest(prompt: ModelPrompt(system: system, messages: sent), settings: params, sessionID: request.sessionID)
    }
}

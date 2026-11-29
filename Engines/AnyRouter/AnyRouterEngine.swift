import Foundation

/// Reads the signed-in user's key. The engine never stores or logs it.
protocol TokenStoring: Sendable {
    func token() -> String?
    func clear()
}

/// AnyRouter cloud models over the OpenAI-compatible API.
struct AnyRouterEngine: ModelProvider {
    var source: ModelSource { .anyrouter }

    let tokens: any TokenStoring
    let session: URLSession
    let config: AnyRouterConfig
    let onUnauthorized: @Sendable () async -> Void
    /// Where attached photos are read from when a vision model gets them.
    let attachments: AttachmentStore
    /// The last real prompt tokens over the estimate, per model (agent v2 U19). Shared by every model this engine makes.
    let calibration = TokenCalibration()

    init(
        tokens: any TokenStoring,
        config: AnyRouterConfig = .standard,
        session: URLSession = .shared,
        attachments: AttachmentStore = .shared,
        onUnauthorized: @escaping @Sendable () async -> Void = {}
    ) {
        self.attachments = attachments
        self.tokens = tokens
        self.config = config
        self.session = session
        self.onUnauthorized = onUnauthorized
    }

    func availableModels() async throws -> [ModelDescriptor] {
        let (models, usable) = try await fetchCatalog()
        return models.descriptors(usable: usable)
    }

    /// Decision models from the same catalog call. They are not chat models, so they are not in `availableModels()`.
    func decisionModels() async throws -> [ModelDescriptor] {
        let (models, usable) = try await fetchCatalog()
        return models.decisionDescriptors(usable: usable)
    }

    private func fetchCatalog() async throws -> (models: ModelsResponse, usable: Bool) {
        let key = tokens.token()
        var request = URLRequest(url: config.baseURL.appending(path: "models"))
        // The picker waits for this list; do not let a dead connection hold it for a minute.
        request.timeoutInterval = 15
        applyHeaders(&request, key: key)
        let (data, response) = try await session.data(for: request)
        let status = AnyRouterError.status(of: response)
        if status == 401, key != nil {
            tokens.clear()
            await onUnauthorized()
        }
        guard (200..<300).contains(status) else {
            throw AnyRouterError.http(status: status, message: AnyRouterError.message(from: data, status: status))
        }
        // Entries that do not read are skipped inside `ModelsResponse`; only a body that is not a catalog fails here.
        guard let decoded = try? JSONDecoder().decode(ModelsResponse.self, from: data) else { throw AnyRouterError.badResponse }
        return (decoded, key != nil && status != 401)
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        AnyRouterModel(engine: self, descriptor: descriptor)
    }

    /// Most tool rounds one reply may take. After that the model is told to answer without tools.
    static let maxToolSteps = 8

    /// One request: text and reasoning go out as they arrive; the proposed calls, usage, metadata and finish reason
    /// at the end.
    fileprivate func streamRound(_ request: URLRequest, emit: (ModelPart) -> Void) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        let status = AnyRouterError.status(of: response)
        guard (200..<300).contains(status) else {
            var body = Data()
            try await bytes.forEachChunk { chunk in
                body.append(chunk)
                return body.count <= 16 * 1024
            }
            if status == 401 {
                tokens.clear()
                await onUnauthorized()
                throw AnyRouterError.signedOut
            }
            throw AnyRouterError.http(status: status, message: AnyRouterError.message(from: body, status: status))
        }

        var parser = SSEParser()
        var decoder = ChatChunkDecoder()
        var usage: Usage?
        var metadata: ResponseMetadata?
        func handle(_ payloads: [String]) throws {
            for payload in payloads {
                for delta in try decoder.decode(payload) {
                    switch delta {
                    case .text(let piece):
                        emit(.text(piece))
                    case .reasoning(let piece):
                        emit(.reasoning(piece))
                    case .usage(let next):
                        usage = next
                    case .metadata(let next):
                        metadata = next
                    case .finish, .toolCall, .toolResult, .wrote:
                        break
                    }
                }
            }
        }
        try await bytes.forEachChunk(endingAt: 0x0A) { chunk in
            try handle(parser.feed(chunk))
            return true
        }
        try handle(parser.finish())
        for call in decoder.toolCalls { emit(.toolCall(call)) }
        if let usage { emit(.usage(usage)) }
        if let metadata { emit(.metadata(metadata)) }
        emit(.finish(reason: decoder.finishReason))
    }

    /// A finished round as the API wants it back: the assistant's turn with its calls, then one `tool` message per result.
    static func wireMessages(_ round: AgentRound) -> [[String: Any]] {
        [assistantMessage(text: round.text, calls: round.calls)]
            + zip(round.calls, round.results).map { call, result in ["role": "tool", "tool_call_id": call.id, "content": result.text] }
    }

    /// The assistant turn that asked for tools, replayed to the model together with the results.
    static func assistantMessage(text: String, calls: [ToolCall]) -> [String: Any] {
        [
            "role": "assistant",
            "content": text.isEmpty ? NSNull() : text,
            "tool_calls": calls.map { call -> [String: Any] in
                [
                    "id": call.id,
                    "type": "function",
                    "function": ["name": call.name, "arguments": call.argumentsJSON],
                ]
            },
        ]
    }

    // MARK: Request building

    func makeChatRequest(
        key: String,
        model: ModelDescriptor,
        prompt: ModelPrompt,
        params: GenerationParams,
        tools: [ToolSpec] = [],
        toolChoice: ToolChoice = .auto,
        sessionID: UUID? = nil,
        cacheBreakpoints: Bool = false
    ) throws -> URLRequest {
        var wire: [[String: Any]] = []
        if let system = prompt.system, !system.isEmpty {
            wire.append(["role": "system", "content": system])
        }
        let sendsImages = model.supportsVision
        wire += prompt.messages.flatMap { Self.wireMessages($0, sendsImages: sendsImages, store: attachments) }
        if cacheBreakpoints { wire = Self.markingBreakpoints(wire) }

        var body: [String: Any] = [
            "model": Self.wireModelID(model.id),
            "messages": wire,
            "stream": true,
            "stream_options": ["include_usage": true],
            "temperature": params.temperature,
            "top_p": params.topP,
        ]
        if let max = params.maxTokens { body["max_tokens"] = max }
        if let sessionID { body["session_id"] = sessionID.uuidString }
        if !tools.isEmpty {
            body["tools"] = tools.map(Self.wireTool)
            body["tool_choice"] = toolChoice == .auto ? "auto" : "none"
        }

        var request = URLRequest(url: config.baseURL.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        // Sorted keys: Swift orders a dictionary's keys by a seed taken from its storage, so without them the same request
        // could be written with another key order and miss the provider's prompt cache (agent v2 U10).
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        applyHeaders(&request, key: key)
        return request
    }

    /// Anthropic's prompt-cache breakpoints (agent v2 U16): the system text and the last message become text parts, and
    /// the last part of each gets `cache_control`. A message with no text is left as it is, since Anthropic refuses
    /// `cache_control` on an empty text block.
    static func markingBreakpoints(_ wire: [[String: Any]]) -> [[String: Any]] {
        var marked = wire
        if let system = marked.firstIndex(where: { $0["role"] as? String == "system" }) {
            marked[system] = marking(marked[system])
        }
        if let last = marked.indices.last { marked[last] = marking(marked[last]) }
        return marked
    }

    private static func marking(_ message: [String: Any]) -> [String: Any] {
        var parts: [[String: Any]]
        switch message["content"] {
        case let text as String where !text.isEmpty: parts = [["type": "text", "text": text]]
        case let existing as [[String: Any]] where !existing.isEmpty: parts = existing
        default: return message
        }
        parts[parts.count - 1]["cache_control"] = ["type": "ephemeral"]
        var marked = message
        marked["content"] = parts
        return marked
    }

    /// A message as the API reads it. A reply sent with its run (agent v2 U5b) is each round exactly as the run sent it,
    /// then the answer, so the request after a tool run starts with the one before it.
    static func wireMessages(_ message: ModelMessage, sendsImages: Bool, store: AttachmentStore) -> [[String: Any]] {
        guard let rounds = message.toolRounds else { return [wireMessage(message, sendsImages: sendsImages, store: store)] }
        return rounds.flatMap { round -> [[String: Any]] in
            if !round.calls.isEmpty { return wireMessages(round) }
            return round.text.isEmpty ? [] : [["role": "assistant", "content": round.text]]
        }
    }

    /// One chat message. A vision model gets photos as OpenAI content parts (`image_url` with a data URL);
    /// every other model gets the message and its files as plain text.
    static func wireMessage(_ message: ModelMessage, sendsImages: Bool, store: AttachmentStore) -> [String: Any] {
        let text = AttachmentPrompt.text(for: message, sendsImages: sendsImages)
        let images = sendsImages && message.role == .user ? message.attachments.filter { $0.kind == .image } : []
        guard !images.isEmpty else { return ["role": message.role.rawValue, "content": text] }
        var parts: [[String: Any]] = []
        if !text.isEmpty { parts.append(["type": "text", "text": text]) }
        for image in images {
            guard let data = store.data(for: image) else {
                parts.append(["type": "text", "text": "[Image: \(image.filename). The file is missing.]"])
                continue
            }
            parts.append(["type": "image_url",
                          "image_url": ["url": "data:\(image.mimeType);base64,\(data.base64EncodedString())"]])
        }
        return ["role": message.role.rawValue, "content": parts]
    }

    /// OpenAI `tools` entry. The schema goes as the tool gave it, whole; one that is not a JSON object degrades to "no
    /// arguments".
    static func wireTool(_ spec: ToolSpec) -> [String: Any] {
        var function: [String: Any] = ["name": spec.name, "description": spec.description]
        // `wireObject` is always a JSON object (no arguments when the schema is not one), so it always parses.
        function["parameters"] = try? JSONSerialization.jsonObject(with: Data(spec.schema.wireObject.jsonString().utf8))
        return ["type": "function", "function": function]
    }

    /// `anyrouter/<provider/model>` is our id; the API wants `<provider/model>`.
    static func wireModelID(_ id: String) -> String {
        id.hasPrefix("anyrouter/") ? String(id.dropFirst("anyrouter/".count)) : id
    }

    func applyHeaders(_ request: inout URLRequest, key: String?) {
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.setValue(config.referer, forHTTPHeaderField: "HTTP-Referer")
        request.setValue(config.clientName, forHTTPHeaderField: "X-AnyRouter-Title")
        request.setValue(config.source, forHTTPHeaderField: "X-AnyRouter-Source")
        request.setValue(config.version, forHTTPHeaderField: "X-AnyRouter-Version")
        request.setValue(config.categories, forHTTPHeaderField: "X-AnyRouter-Categories")
    }
}

/// One AnyRouter model: one request a round (agent v2 K2a). Earlier rounds of the run go back as the assistant's
/// `tool_calls` and their `tool` messages. With tools off the request still lists the tools (the history mentions them)
/// but sets `tool_choice` to `none`.
struct AnyRouterModel: ChatModel {
    let engine: AnyRouterEngine
    let descriptor: ModelDescriptor

    /// Cloud results are sent whole; old ones are cleared only in large steps, and only when the window is known.
    var traits: ModelTraits {
        ModelTraits(
            budget: ContextBudget.of(descriptor),
            maxToolRounds: AnyRouterEngine.maxToolSteps, runsSubagents: true)
    }

    /// The estimate scaled by what the provider counted last time for this model (agent v2 U19).
    func countTokens(_ request: ModelRequest) -> Int {
        engine.calibration.scaled(Self.estimate(request), for: descriptor.id)
    }

    /// The text's tokens by `TokenCountLogic`, before calibration.
    static func estimate(_ request: ModelRequest) -> Int {
        let sent = [request.prompt.system].compactMap { $0 } + request.prompt.messages.flatMap(\.readTexts)
        return sent.reduce(0) { $0 + TokenCountLogic.estimate($1) + PromptAssembler.perMessageTokens }
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let key = engine.tokens.token() else { throw AnyRouterError.signedOut }
                    let urlRequest = try engine.makeChatRequest(
                        key: key, model: descriptor, prompt: request.prompt, params: request.settings, tools: request.tools,
                        toolChoice: request.toolChoice, sessionID: request.sessionID, cacheBreakpoints: request.cacheBreakpoints)
                    let estimate = Self.estimate(request)
                    try await engine.streamRound(urlRequest) { part in
                        if case .usage(let usage) = part { engine.calibration.record(real: usage.input, estimate: estimate, for: descriptor.id) }
                        _ = continuation.yield(part)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

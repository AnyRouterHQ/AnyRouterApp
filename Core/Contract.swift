import Foundation

enum ModelSource: String, Codable, Sendable { case apple, gguf, mlx, anyrouter }

struct ModelDescriptor: Identifiable, Hashable, Codable, Sendable {
    /// "apple/foundation", "gguf/<hf-repo>/<file>", "mlx/<hf-repo>", "anyrouter/<provider/model>"
    var id: String
    var source: ModelSource
    var displayName: String
    var contextLength: Int?
    /// "chat", "vision", "tools", ...
    var capabilities: ModelCapabilities
    /// Local models only.
    var sizeBytes: Int64?
    /// Remote and Apple models: true when usable.
    var isInstalled: Bool
    /// One-line description from the provider, when it has one.
    var summary: String? = nil
    /// Cloud models only: price, availability and size of the routing pool.
    var cloud: CloudInfo? = nil
    /// Local catalog models: their family's logo key from the catalog ("llama"), so every variant shows the same mark
    /// whatever its repo is called. Nil for the rest, whose logo comes from the id.
    var familyLogo: String? = nil
}

struct ModelMessage: Identifiable, Hashable, Codable, Sendable {
    enum Role: String, Codable, Sendable { case system, user, assistant }

    /// One piece of a message (agent v2 K1b). It wraps the stored attachment, call and result types unchanged, so a
    /// saved reply still reads. Each engine renders the parts its own way.
    enum Part: Hashable, Codable, Sendable {
        case text(String)
        case attachment(ChatAttachment)
        case toolCall(ToolCall)
        case toolResult(ToolResult)

        var isText: Bool {
            if case .text = self { true } else { false }
        }
    }

    var id: UUID
    var role: Role
    var parts: [Part]
    var createdAt: Date

    init(id: UUID = UUID(), role: Role, parts: [Part], createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.parts = parts
        self.createdAt = createdAt
    }

    /// A message of text and files, as a person writes one: the text first, then the files in order.
    init(id: UUID = UUID(), role: Role, content: String, createdAt: Date = Date(), attachments: [ChatAttachment] = []) {
        let text: [Part] = content.isEmpty ? [] : [.text(content)]
        self.init(id: id, role: role, parts: text + attachments.map(Part.attachment), createdAt: createdAt)
    }

    /// The message's text parts, in order. Setting it keeps one text part where the first one was, or puts it first.
    var content: String {
        get {
            parts.compactMap { part -> String? in
                if case .text(let text) = part { return text }
                return nil
            }.joined()
        }
        set {
            let at = parts.firstIndex(where: \.isText) ?? 0
            parts.removeAll(where: \.isText)
            if !newValue.isEmpty { parts.insert(.text(newValue), at: at) }
        }
    }

    /// What a model reads of this message, for counting tokens: its text, then each call's arguments and each result.
    var readTexts: [String] {
        [content] + parts.compactMap { part -> String? in
            switch part {
            case .toolCall(let call): return call.argumentsJSON
            case .toolResult(let result): return result.text
            case .text, .attachment: return nil
            }
        }
    }

    /// Files and photos attached to a user message.
    var attachments: [ChatAttachment] {
        parts.compactMap { part -> ChatAttachment? in
            if case .attachment(let attachment) = part { return attachment }
            return nil
        }
    }
}

struct GenerationParams: Codable, Sendable {
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var maxTokens: Int? = nil
    var systemPrompt: String? = nil
    /// The user message whose photos a vision model reads as images; nil means the last user message. A local tool run
    /// sets it to the turn's own message, because each tool round adds a user message with the results and no photos.
    var imagesFrom: UUID? = nil
}

enum ChatDelta: Sendable, Equatable {
    /// Append-only suffix.
    case text(String)
    /// Append-only suffix of what the model thinks before it answers. Shown apart from the answer and never sent back.
    case reasoning(String)
    case usage(Usage)
    case done(finishReason: String?)
    /// The model asked for a tool. Emitted once per call, before it runs.
    case toolCall(ToolCall)
    /// Outcome of a call the engine ran through its `ToolHost`.
    case toolResult(ToolResult)
    /// Who served the reply, its cost and token counts. Sent once, before `.done`.
    case metadata(ResponseMetadata)
}

/// Dropping the consumer Task must stop generation; implementations use `continuation.onTermination`.
protocol ChatEngine: Sendable {
    var source: ModelSource { get }
    func availableModels() async throws -> [ModelDescriptor]
    func stream(model: ModelDescriptor, messages: [ModelMessage], params: GenerationParams)
        -> AsyncThrowingStream<ChatDelta, Error>
    /// Same, with tools the model may call. Engines that cannot call tools keep the default, which
    /// ignores `tools` and streams plain text.
    func stream(model: ModelDescriptor, messages: [ModelMessage], params: GenerationParams, tools: (any ToolHost)?)
        -> AsyncThrowingStream<ChatDelta, Error>
}

extension ChatEngine {
    func stream(model: ModelDescriptor, messages: [ModelMessage], params: GenerationParams, tools: (any ToolHost)?)
        -> AsyncThrowingStream<ChatDelta, Error> {
        stream(model: model, messages: messages, params: params)
    }
}

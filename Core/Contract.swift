import Foundation

enum ModelSource: String, Codable, Sendable { case apple, gguf, mlx, anyrouter }

struct ModelDescriptor: Identifiable, Hashable, Codable, Sendable {
    /// "apple/foundation", "gguf/<hf-repo>/<file>", "mlx/<hf-repo>", "anyrouter/<provider/model>"
    var id: String
    var source: ModelSource
    var displayName: String
    var contextLength: Int?
    var capabilities: ModelCapabilities
    var sizeBytes: Int64?
    var isInstalled: Bool
    var summary: String? = nil
    var cloud: CloudInfo? = nil
    /// Local catalog models: their family's logo key from the catalog ("llama"), so every variant shows the same mark
    /// whatever its repo is called. Nil for the rest, whose logo comes from the id.
    var familyLogo: String? = nil
    /// Cloud catalog models: what the model reads and writes. Nil when unknown (local and Apple models, and lists cached
    /// by older builds).
    var inputModalities: Set<Modality>? = nil
    var outputModalities: Set<Modality>? = nil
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
    /// A local reply's text exactly as the model generated it, set only on a request to the model that wrote it (agent v2
    /// K3b4). The engine writes it back byte for byte, so its kept context reads the next turn as an append; `content`
    /// stays the answer the chat shows.
    var written: String? = nil

    init(id: UUID = UUID(), role: Role, parts: [Part], createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.parts = parts
        self.createdAt = createdAt
    }

    init(id: UUID = UUID(), role: Role, content: String, createdAt: Date = Date(), attachments: [ChatAttachment] = []) {
        let text: [Part] = content.isEmpty ? [] : [.text(content)]
        self.init(id: id, role: role, parts: text + attachments.map(Part.attachment), createdAt: createdAt)
    }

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

    var readTexts: [String] {
        [content] + parts.compactMap { part -> String? in
            switch part {
            case .toolCall(let call): return call.argumentsJSON
            case .toolResult(let result): return result.text
            case .text, .attachment: return nil
            }
        }
    }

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
    /// The user message whose photos a vision model reads as images; nil means the last user message. A local tool run
    /// sets it to the turn's own message, because each tool round adds a user message with the results and no photos.
    var imagesFrom: UUID? = nil
    /// The chat's Thinking switch. False sends what an engine sends without it.
    var thinking = false
}

enum ModelPart: Sendable, Equatable {
    /// Append-only suffix.
    case text(String)
    /// Append-only suffix of what the model thinks before it answers. Shown apart from the answer and never sent back.
    case reasoning(String)
    case usage(Usage)
    case finish(reason: String?)
    case toolCall(ToolCall)
    case toolResult(ToolResult)
    case metadata(ResponseMetadata)
    /// A round's whole text as the model wrote it, calls included, when it is not the text shown (a local model writes its
    /// calls inline). The `Agent` sends it back in the next round and never passes it on.
    case wrote(String)
}

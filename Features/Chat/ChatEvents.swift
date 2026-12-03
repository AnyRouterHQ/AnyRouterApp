import Foundation

/// A change in the chat that gets a quiet line in the conversation: another model, thinking on or off, Chat or Task mode,
/// a compaction. One enum, one pure function (`ChatEvents.make`), one view (`ChatEventRow`, and `CompactionDivider` for
/// the compaction, which opens to its summary).
struct ChatEvent: Equatable, Identifiable {
    enum Kind: Equatable {
        case model(name: String)
        case thinking(on: Bool)
        case mode(task: Bool)
        case compacted(Compaction)

        /// The `chat.event.<kind>` accessibility identifier suffix.
        var key: String {
            switch self {
            case .model: "model"
            case .thinking: "thinking"
            case .mode: "mode"
            case .compacted: "compacted"
            }
        }

        /// The line's words; nil for a compaction, whose row writes its own.
        var text: String? {
            switch self {
            case .model(let name): "Switched to \(name)"
            case .thinking(let on): on ? "Thinking on" : "Thinking off"
            case .mode(let task): task ? "Task mode on: tools can run" : "Chat mode"
            case .compacted: nil
            }
        }

        var symbol: String {
            switch self {
            case .model: "arrow.left.arrow.right"
            case .thinking: "brain"
            case .mode(let task): task ? "wrench.and.screwdriver" : "bubble.left"
            case .compacted: "rectangle.compress.vertical"
            }
        }
    }

    let id: String
    let kind: Kind
}

/// The events of one chat, by the message they sit next to.
struct ChatEvents: Equatable {
    /// Above this message. A change shows above the question that was sent with it, so the question and its reply stay together.
    var before: [UUID: [ChatEvent]] = [:]
    /// Below this message: a compaction sits under the last message it folded.
    var after: [UUID: [ChatEvent]] = [:]

    /// Compares each reply with the one before it: its model, and the thinking and tools settings it was sent with. The
    /// first reply sets the baseline, and a reply stored before a setting was recorded (nil) says nothing about it.
    static func make(messages: [MessageRecord], compactions: [Compaction]) -> ChatEvents {
        var events = ChatEvents()
        var model: String?
        var thinking: Bool?
        var tools: Bool?
        for (index, message) in messages.enumerated() where message.role == .assistant {
            let anchor = index > 0 && messages[index - 1].role == .user ? messages[index - 1].id : message.id
            var found: [ChatEvent] = []
            if let id = message.modelID {
                if let model, model != id { found.append(ChatEvent(id: "model-\(message.id)", kind: .model(name: message.modelName ?? id))) }
                model = id
            }
            if let on = message.thinkingWasOn {
                if let thinking, thinking != on { found.append(ChatEvent(id: "thinking-\(message.id)", kind: .thinking(on: on))) }
                thinking = on
            }
            if let on = message.toolsWereOn {
                if let tools, tools != on { found.append(ChatEvent(id: "mode-\(message.id)", kind: .mode(task: on))) }
                tools = on
            }
            if !found.isEmpty { events.before[anchor, default: []] += found }
        }
        for compaction in compactions {
            events.after[compaction.lastMessageID, default: []].append(ChatEvent(id: "compacted-\(compaction.id)", kind: .compacted(compaction)))
        }
        return events
    }
}

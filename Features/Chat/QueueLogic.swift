import Foundation

struct QueueItem: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var text: String
    var attachments: [ChatAttachment] = []
    // Optional, so a queue stored by an older build still decodes.
    var mentions: [QueuedMention]?
    var presetSkill: String?
    /// `MessageRecord.origin` of the message it becomes.
    var origin: String?
    var authorship: MessageAuthorship?

    var mentionItems: [MentionItem] { mentions?.map(\.item) ?? [] }
}

/// What a @mention keeps while its message waits. Only the kind and a plugin's title reach the request, so the chip's icon is not stored.
enum QueuedMention: Codable, Equatable, Sendable {
    case plugin(sourceID: String, title: String)
    case file(attachmentID: UUID, filename: String)
    case preset(presetID: String)
    case bot(id: String, name: String, face: String?)

    /// Nil for a command, which runs at once and never waits with a message.
    init?(_ item: MentionItem) {
        switch item.kind {
        case .plugin(let sourceID): self = .plugin(sourceID: sourceID, title: item.title)
        case .file(let attachmentID, let filename): self = .file(attachmentID: attachmentID, filename: filename)
        case .preset(let presetID): self = .preset(presetID: presetID)
        case .bot(let id, let face): self = .bot(id: id, name: item.title, face: face)
        case .command: return nil
        }
    }

    var item: MentionItem {
        switch self {
        case .plugin(let sourceID, let title):
            MentionItem(kind: .plugin(sourceID: sourceID), title: title, trailing: ComposerMention.pluginLabel, icon: .symbol("at"))
        case .file(let attachmentID, let filename):
            MentionItem(kind: .file(attachmentID: attachmentID, filename: filename), title: filename, trailing: ComposerMention.fileLabel, icon: .symbol("at"))
        case .preset(let presetID):
            MentionItem(kind: .preset(presetID: presetID), title: presetID, trailing: ComposerMention.presetLabel, icon: .symbol("at"))
        case .bot(let id, let name, let face):
            MentionItem(kind: .bot(id: id, face: face), title: name, trailing: "", icon: .symbol("at"))
        }
    }
}

struct MessageQueue: Codable, Equatable, Sendable {
    var items: [QueueItem] = []
    var isPaused = false

    var isEmpty: Bool { items.isEmpty }
}

enum ReplyEnd: Equatable, Sendable {
    case finished, failed, stopped
}

struct QueueStep: Equatable, Sendable {
    var queue: MessageQueue
    var next: QueueItem?
}

enum QueueLogic {
    static func enqueue(_ queue: MessageQueue, _ item: QueueItem) -> MessageQueue {
        var result = queue
        result.items.append(item)
        return result
    }

    static func remove(_ queue: MessageQueue, id: QueueItem.ID) -> MessageQueue {
        var result = queue
        result.items.removeAll { $0.id == id }
        return settled(result)
    }

    static func edit(_ queue: MessageQueue, id: QueueItem.ID, text: String) -> MessageQueue {
        var result = queue
        guard let index = result.items.firstIndex(where: { $0.id == id }) else { return queue }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && result.items[index].attachments.isEmpty { return remove(queue, id: id) }
        if MessageAuthorship.isPaste(from: result.items[index].text, to: trimmed) { result.items[index].authorship = .mixed }
        result.items[index].text = trimmed
        return result
    }

    static func finish(_ queue: MessageQueue, _ end: ReplyEnd) -> QueueStep {
        end == .finished ? next(queue) : QueueStep(queue: pause(queue), next: nil)
    }

    static func next(_ queue: MessageQueue) -> QueueStep {
        guard !queue.isPaused, !queue.isEmpty else { return QueueStep(queue: queue, next: nil) }
        var result = queue
        let first = result.items.removeFirst()
        return QueueStep(queue: result, next: first)
    }

    static func pause(_ queue: MessageQueue) -> MessageQueue {
        var result = queue
        result.isPaused = !queue.isEmpty
        return result
    }

    static func resume(_ queue: MessageQueue) -> QueueStep {
        var result = queue
        result.isPaused = false
        return next(result)
    }

    static func sendNow(_ queue: MessageQueue, id: QueueItem.ID) -> QueueStep {
        guard let index = queue.items.firstIndex(where: { $0.id == id }) else { return QueueStep(queue: queue, next: nil) }
        var result = queue
        let item = result.items.remove(at: index)
        result.isPaused = false
        return QueueStep(queue: settled(result), next: item)
    }

    static func requeue(_ queue: MessageQueue, _ item: QueueItem) -> MessageQueue {
        var result = queue
        result.items.insert(item, at: 0)
        result.isPaused = true
        return result
    }

    static func resumeTitle(count: Int) -> String { "Send queued (\(count))" }

    private static func settled(_ queue: MessageQueue) -> MessageQueue {
        var result = queue
        if result.isEmpty { result.isPaused = false }
        return result
    }
}

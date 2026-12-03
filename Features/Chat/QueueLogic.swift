import Foundation

struct QueueItem: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var text: String
    var attachments: [ChatAttachment] = []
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

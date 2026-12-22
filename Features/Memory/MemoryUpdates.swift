import Foundation
import SwiftData

extension MemoryStore {
    /// Every item, or none when the store cannot be read: reading memory never stops a reply.
    var items: [MemoryRecord] { (try? all()) ?? [] }

    /// Saves what the user's message asks to remember, by the Memory settings: the rows for the reply. None when it asks
    /// nothing, memory is off (in Settings or for this chat), or it is an automatic save and those are off. An item from a
    /// chat with a model on this device stays off cloud models.
    func remember(
        _ text: String, messageID: UUID, thread: ThreadRecord, source: ModelSource, settings: AppSettings
    ) -> [MemoryUpdate] {
        guard settings.useMemory, !thread.memoryOff, let candidate = RememberLogic.candidate(in: text),
              candidate.explicit || settings.saveMemoriesAutomatically else { return [] }
        let from = origin(of: messageID, in: thread)
        return [save(
            candidate.text, kind: candidate.kind, origin: from == MessageRecord.choiceOrigin ? .modelTool : .askedInChat,
            source: source, threadID: thread.id, messageID: messageID, readOutside: from != nil)]
    }

    /// Saves what the on-device model found in the user's message (unit M6) as extracted items that stay off cloud models.
    /// Only a saved item is a row: a repeat or a refusal is not worth a line the user did not ask for.
    func rememberExtracted(_ statements: [String], messageID: UUID, thread: ThreadRecord) -> [MemoryUpdate] {
        let isOutside = origin(of: messageID, in: thread) != nil
        return statements.map {
            save(
                $0, kind: .fact, origin: .extracted, source: .apple, threadID: thread.id, messageID: messageID, readOutside: isOutside)
        }.filter { $0.outcome == .saved }
    }

    /// What the app takes from a message is the user's own text, unless the message is a copy or a choice that a model wrote.
    private func origin(of messageID: UUID, in thread: ThreadRecord) -> String? {
        thread.messages.first { $0.id == messageID }?.origin
    }

    func pin(_ text: String, from reply: MessageRecord) throws {
        let source = reply.modelID.flatMap { ModelSource(rawValue: String($0.prefix { $0 != "/" })) } ?? .apple
        let update = save(
            text, kind: .note, origin: .askedInChat, source: source, threadID: reply.thread?.id, messageID: reply.id,
            readOutside: OutsideText.isRead(before: reply))
        reply.memoryUpdates.append(update)
        try context.save()
    }

    /// An item from a chat with a model on this device stays off cloud models (`deviceOnly`). A refusal is a row too.
    func save(
        _ text: String, kind: MemoryKind, origin: MemoryOrigin, source: ModelSource, threadID: UUID?, messageID: UUID, readOutside: Bool
    ) -> MemoryUpdate {
        let scope: MemoryScope = source == .anyrouter ? .everywhere : .deviceOnly
        do {
            let record = try add(
                text, kind: kind, origin: origin, scope: scope, sourceThreadID: threadID, sourceMessageID: messageID,
                readOutside: readOutside)
            return MemoryUpdate(memoryID: record.id, text: record.text, outcome: .saved)
        } catch MemoryError.duplicate {
            return MemoryUpdate(text: text, outcome: .alreadySaved)
        } catch {
            return MemoryUpdate(text: text, outcome: .refused(error.localizedDescription))
        }
    }

    func undo(_ update: MemoryUpdate, on message: MessageRecord) throws {
        if let item = update.agentItem {
            try AgentStore(context: context).undo(item, text: update.text, wasRemoved: update.outcome == .removed)
        } else if update.outcome == .removed {
            try add(update.text, kind: update.kind ?? .note, origin: .modelTool, scope: update.scope ?? .deviceOnly)
        } else if let record = try record(update.memoryID) {
            context.delete(record)
        }
        message.memoryUpdates = message.memoryUpdates.map {
            $0.id == update.id ? MemoryUpdate(id: $0.id, text: $0.text, outcome: .undone) : $0
        }
        try context.save()
    }

    func edit(_ update: MemoryUpdate, to text: String, on message: MessageRecord) throws {
        if let item = update.agentItem {
            guard let saved = try AgentStore(context: context).edit(item, text: text) else { return }
            message.memoryUpdates = message.memoryUpdates.map {
                $0.id == update.id ? MemoryUpdate(id: $0.id, text: saved, outcome: $0.outcome, agentItem: item) : $0
            }
            try context.save()
            return
        }
        guard let record = try record(update.memoryID) else { return }
        try edit(record, text: text)
        message.memoryUpdates = message.memoryUpdates.map {
            $0.id == update.id ? MemoryUpdate(id: $0.id, memoryID: record.id, text: record.text, outcome: $0.outcome) : $0
        }
        try context.save()
    }

    func forget(_ id: UUID) throws {
        guard let record = try record(id) else { return }
        try delete(record)
    }

    func record(_ id: UUID?) throws -> MemoryRecord? {
        guard let id else { return nil }
        return try context.fetch(FetchDescriptor<MemoryRecord>(predicate: #Predicate { $0.id == id })).first
    }
}

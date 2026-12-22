import Foundation
import SwiftData

/// The memory side of a tidy. `AgentRunner` asks the model in between.
extension AgentStore {
    /// What the agent remembers, for a tidy. Only what the agent itself saved for itself may change.
    func tidyNotes(of id: String) -> [AgentTidyLogic.Note] {
        memory(for: id).map {
            AgentTidyLogic.Note(id: $0.id, text: $0.text, createdAt: $0.createdAt, isFixed: !$0.isAgentsOwn)
        }
    }

    /// Whether there is enough to tidy and a run could start without the user: the agent is active, of this account, not
    /// at work or waiting for an answer, and within its limit of runs.
    func mayTidy(_ record: AgentInstanceRecord, now: Date) -> Bool {
        guard record.status == .active, accountBlock(record.id) == nil,
            AgentTidyLogic.isDue(tidyNotes(of: record.id), since: record.tidiedAt, now: now)
        else { return false }
        return occupation(of: record.id) == nil && reachedLimit(of: record, now: now) == nil
    }

    /// Makes all the changes or none. False when the agent may no longer be tidied, or a note that the model read is not as
    /// it was: the user, a run or a sync was faster.
    func tidy(_ id: String, _ changes: AgentTidyLogic.Changes, read: [AgentTidyLogic.Note], now: Date) throws -> Bool {
        guard let context, let record = agent(id), mayTidy(record, now: now) else { return false }
        let present = tidyNotes(of: id)
        guard read.allSatisfy({ present.contains($0) }) else { return false }
        let items = memory(for: id)
        // The model had all the notes in front of it, so a new text may repeat any of them.
        let readOutside = items.contains(where: \.mayHoldOutsideText)
        // What others have not saved yet must not go back with a tidy that fails.
        try context.save()
        do {
            try change { context in
                var kept: [AgentTidyLogic.Kept] = []
                for item in items {
                    let (text, into) = (changes.rewritten[item.id], changes.removed[item.id])
                    guard text != nil || into != nil else { continue }
                    kept.append(AgentTidyLogic.Kept(
                        id: item.id, text: item.text, kind: item.kind, source: item.source, createdAt: item.createdAt,
                        rewritten: text, into: into, readOutside: item.readOutside))
                    if let text {
                        try rewrite(item, text: text, source: .tidy, readOutside: readOutside, in: context, now: now)
                    } else {
                        try erase(item, in: context, now: now)
                    }
                }
                (record.tidiedAt, record.tidiedNotes) = (now, kept)
            }
        } catch {
            context.rollback()
            throw error
        }
        return true
    }

    // MARK: - Undo

    /// How many notes of the last tidy can still be brought back.
    func tidiedCount(for id: String) -> Int { agent(id).map { undoable(of: $0).count } ?? 0 }

    /// Brings back what the last tidy changed or removed. A note that was edited or deleted since stays as it is now.
    func undoTidy(for id: String, now: Date = Date()) throws {
        let record = try owned(id)
        // First the changed notes: one that took in a removed note may still have its text.
        for note in undoable(of: record).sorted(by: { $0.into == nil && $1.into != nil }) {
            do {
                if note.into == nil, let item = memory(for: id).first(where: { $0.id == note.id }) {
                    try editMemory(item, text: note.text, source: note.source, readOutside: note.readOutside, now: now)
                } else {
                    let item = try addMemory(
                        note.text, kind: note.kind, source: note.source, readOutside: note.readOutside, for: id, now: now)
                    item.createdAt = note.createdAt
                }
            } catch AgentStoreError.memoryDuplicate {
                // The agent or the user wrote it again.
            }
            try change { _ in record.tidiedNotes.removeAll { $0.id == note.id } }
        }
    }

    /// A text that is edited or deleted is gone at once, so what a tidy kept of it goes too.
    func forgetTidied(_ item: AgentMemoryItem, withRemoved: Bool) {
        guard let record = item.agentID.flatMap({ agent($0) }), record.tidiedNotesJSON != nil else { return }
        record.tidiedNotes.removeAll { $0.id == item.id || (withRemoved && $0.into == item.id) }
    }

    private func undoable(of record: AgentInstanceRecord) -> [AgentTidyLogic.Kept] {
        let items = memory(for: record.id)
        return record.tidiedNotes.filter { note in
            if let into = note.into { return items.contains { $0.id == into } }
            return items.contains { $0.id == note.id && $0.text == note.rewritten && $0.source == .tidy }
        }
    }
}

private extension AgentInstanceRecord {
    var tidiedNotes: [AgentTidyLogic.Kept] {
        get { tidiedNotesJSON.flatMap { try? JSONDecoder().decode([AgentTidyLogic.Kept].self, from: $0) } ?? [] }
        set { tidiedNotesJSON = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }
}

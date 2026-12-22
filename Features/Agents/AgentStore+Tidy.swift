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
        // What others have not saved yet must not go back with a tidy that fails.
        try context.save()
        do {
            try change { context in
                for item in items {
                    if changes.removed.contains(item.id) {
                        try erase(item, in: context, now: now)
                    } else if let text = changes.rewritten[item.id] {
                        try rewrite(item, text: text, source: .tidy, in: context, now: now)
                    }
                }
                record.tidiedAt = now
            }
        } catch {
            context.rollback()
            throw error
        }
        return true
    }
}

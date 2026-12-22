import Foundation
import SwiftData

extension ChatViewModel {
    func memoryProfile(for thread: ThreadRecord, model: ModelDescriptor) -> String? {
        let items = MemoryStore(context: context).items.map {
            MemoryProfileLogic.Item(id: $0.id, kind: $0.kind, text: $0.text, scope: $0.scope, createdAt: $0.createdAt)
        }
        if thread.profileSnapshot == nil { thread.profileSnapshot = MemoryProfileLogic.frozen(items) }
        guard settings.useMemory, !thread.memoryOff, let frozen = thread.profileSnapshot else { return nil }
        return MemoryProfileLogic.render(
            items, frozen: frozen, toCloud: OfflineLogic.needsNetwork(model),
            deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats, budget: PromptBudget.forModel(model).profile)
    }

    func memoryRecall(for thread: ThreadRecord, model: ModelDescriptor) -> [MemoryRecallLogic.Hit] {
        guard settings.useMemory, !thread.memoryOff,
              let question = Self.newestQuestion(in: thread) else { return [] }
        let records = MemoryStore(context: context).items.filter { record in
            (record.kind == .fact || (record.kind == .chatSummary && record.sourceThreadID != thread.id))
                && record.sourceMessageID != question.id
                && MemoryProfileLogic.allows(record.scope, toCloud: OfflineLogic.needsNetwork(model), deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats)
        }
        // At most one memory counts by meaning alone, only when it stands out 3 deviations above the rest (M7, measured in
        // CI 46119393019: 10/13 with no wrong recall and no trap, against BM25's 9/13).
        let semantic = MemoryEmbeddingLogic.strongest(
            MemoryStore(context: context).semanticScores(for: question.content, among: records, embedder: embedder))
        let hits = MemoryRecallLogic.recall(
            question.content, from: records.map { MemoryRecallLogic.Candidate(id: $0.id, text: $0.text, isUsersWords: $0.isUsersWords) },
            budget: PromptBudget.forModel(model).memoryHits, semantic: semantic)
        let used = Set(hits.map(\.candidate.id))
        let now = Date()
        for record in records where used.contains(record.id) {
            record.lastUsedAt = now
            record.useCount += 1
        }
        return hits
    }

    /// After a reply from Apple's model (agent design 2.3, unit M6): when automatic saving is on and the question is a
    /// first-person statement that "remember that" did not already save, the model finds what to keep. Saved items join
    /// the reply as "Memory updated" rows with Undo. Never for GGUF or MLX: a second generation would hold the loaded model.
    func startExtraction(after reply: MessageRecord, in thread: ThreadRecord) -> Task<Void, Never>? {
        guard let extractor, settings.useMemory, settings.saveMemoriesAutomatically, !thread.memoryOff, reply.memoryUpdates.isEmpty,
              reply.modelID.flatMap({ ModelSource(rawValue: String($0.prefix { $0 != "/" })) }) == .apple,
              let question = thread.messages.filter({ $0.role == .user && $0.createdAt <= reply.createdAt }).max(by: { $0.createdAt < $1.createdAt }),
              MemoryExtractionLogic.isFirstPersonStatement(question.content) else { return nil }
        let text = question.content
        let questionID = question.id
        return Task {
            let found = MemoryExtractionLogic.clean(await extractor.statements(in: text), message: text)
            guard !found.isEmpty, !Self.isGone(reply), !Self.isGone(thread) else { return }
            let updates = MemoryStore(context: self.context).rememberExtracted(found, messageID: questionID, thread: thread)
            guard !updates.isEmpty else { return }
            reply.memoryUpdates += updates
            try? self.save(self.context)
        }
    }

    @discardableResult
    func summarizeForMemory() -> Task<Void, Never>? {
        guard settings.useMemory, let thread, !Self.isGone(thread), !thread.memoryOff, phase == .idle, let chat = model else { return nil }
        let store = MemoryStore(context: context)
        let scope = ChatSummaryLogic.scope(replyModelIDs: thread.messages.filter { $0.role == .assistant }.map(\.modelID))
        switch ChatSummaryLogic.action(
            messages: thread.orderedMessages, compactionSummary: thread.compactions.last?.summary,
            summarizedAt: store.summary(of: thread.id)?.updatedAt, changedAt: thread.updatedAt,
            chat: chat, models: models.models, isOnline: isOnline()) {
        case .skip:
            return nil
        case .store(let text):
            try? store.storeSummary(text, for: thread, scope: scope)
            return nil
        case .ask(let plan):
            return Task {
                let text = await ChatSummaryGenerator.summary(for: plan, registry: self.registry)
                if let text, !Self.isGone(thread) { try? MemoryStore(context: self.context).storeSummary(text, for: thread, scope: scope) }
            }
        }
    }
}

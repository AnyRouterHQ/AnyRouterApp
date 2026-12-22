import Foundation
import SwiftData

extension MemoryStore {
    func summary(of threadID: UUID) -> MemoryRecord? {
        items.first { $0.kind == .chatSummary && $0.sourceThreadID == threadID }
    }

    func storeSummary(_ text: String, for thread: ThreadRecord, scope: MemoryScope, now: Date = Date()) throws {
        if let existing = summary(of: thread.id) {
            existing.text = text
            existing.scope = scope
            existing.readOutside = OutsideText.isRead(in: thread)
            existing.updatedAt = now
            try context.save()
        } else {
            try add(
                text, kind: .chatSummary, origin: .extracted, scope: scope, sourceThreadID: thread.id,
                readOutside: OutsideText.isRead(in: thread), now: now)
        }
    }
}

enum ChatSummaryGenerator {
    @MainActor
    static func summary(for plan: ChatSummaryPlan, registry: ModelRegistry) async -> String? {
        var params = GenerationParams()
        params.temperature = 0.2
        params.maxTokens = ChatSummaryLogic.maxTokens
        let request = ModelRequest(prompt: ModelPrompt(system: plan.system, messages: plan.messages), settings: params)
        guard let text = try? await registry.model(for: plan.model).text(for: request) else { return nil }
        return ChatSummaryLogic.clean(text)
    }
}

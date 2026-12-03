import Foundation
import SwiftData

extension ChatViewModel {
    func startTitle(for thread: ThreadRecord, chat: ModelDescriptor) -> Task<Void, Never>? {
        let plan = TitleLogic.plan(
            source: thread.titleSource, messages: thread.orderedMessages, chat: chat, models: models.models, isOnline: isOnline())
        guard let plan else { return nil }
        // Holds the view model on purpose: leaving the chat while the model writes must not lose the title.
        return Task {
            let title = await TitleGenerator.title(for: plan, registry: self.registry)
            guard let title, !Self.isGone(thread), thread.titleSource == .firstMessage else { return }
            thread.title = title
            thread.titleSource = .generated
            try? self.save(self.context)
        }
    }
}

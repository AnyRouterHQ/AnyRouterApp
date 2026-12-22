import Foundation

extension ChatViewModel {
    /// Something is written or attached that was not sent.
    var hasDraft: Bool { !currentDraft.isEmpty }

    /// Typing saves the draft when it rests, not on each key.
    func draftChanged() {
        guard drafts != nil else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.saveDraft() }
        }
    }

    /// A deleted chat keeps no draft.
    func saveDraft() {
        draftTask?.cancel()
        draftTask = nil
        guard let drafts, thread.map({ !Self.isGone($0) }) ?? true else { return }
        let draft = currentDraft
        guard draft != savedDraft else { return }
        savedDraft = draft
        drafts.save(draft, for: id)
    }
}

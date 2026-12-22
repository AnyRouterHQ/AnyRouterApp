import Foundation

extension ChatViewModel {
    /// Sends a choice from a card in the last reply as the next message, and leaves what is in the composer alone. False
    /// when nothing was sent. A cloud model that may not be asked yet gets the words in the composer, whose send asks first; they
    /// stay words that a model wrote.
    func answer(_ text: String, to messageID: UUID) -> Bool {
        guard phase == .idle, messages.last?.id == messageID else { return false }
        if CloudConsentLogic.needsConsent(source: model?.source, accepted: settings.cloudSharingAccepted) {
            fillOffered(input.isEmpty ? text : "\(input)\n\(text)")
            return false
        }
        return sendQueued(QueueItem(text: text, origin: MessageRecord.choiceOrigin))
    }
}

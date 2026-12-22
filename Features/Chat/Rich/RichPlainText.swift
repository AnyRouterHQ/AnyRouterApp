import Foundation

extension MessageRecord {
    /// The message with its cards in words, for every place that shows or sends text only.
    var plainContent: String { role == .assistant ? RichBlocks.markdown(content) : content }
}

extension ModelMessage {
    /// The message as a later request has it: a card reads as its words. `written` stays, since the model on the device
    /// that wrote it goes on from those bytes.
    var withCardsAsText: ModelMessage {
        guard role == .assistant else { return self }
        var message = self
        message.parts = parts.map { part in
            if case .text(let text) = part { .text(RichBlocks.markdown(text)) } else { part }
        }
        return message
    }
}

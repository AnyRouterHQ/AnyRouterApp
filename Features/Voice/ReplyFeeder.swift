import Foundation

/// Turns a reply that grows into the new sentences to speak. The caller passes the whole text so far each time;
/// a different message, or a text that got shorter (a regenerate), starts over. A card is read as its words, when it is whole.
struct ReplyFeeder: Sendable {
    private var messageID: UUID?
    private var fed = 0
    private var chunker = SentenceChunker()

    mutating func update(messageID: UUID, text: String, isFinal: Bool) -> [String] {
        let text = RichBlocks.spoken(text, isLive: !isFinal)
        if messageID != self.messageID || text.count < fed {
            self.messageID = messageID
            fed = 0
            chunker = SentenceChunker()
        }
        let delta = String(text.dropFirst(fed))
        fed = text.count
        var sentences = chunker.push(delta)
        if isFinal { sentences += chunker.finish() }
        return sentences
    }
}

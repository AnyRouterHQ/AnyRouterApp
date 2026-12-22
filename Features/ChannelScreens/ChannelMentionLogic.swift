import Foundation

/// `@Name` in a channel: only the bot with this name answers.
enum ChannelMentionLogic {
    struct Bot: Equatable, Sendable {
        var id: String
        var name: String
    }

    /// The bot whose name was typed out in full at the start of a message, and what is written to it.
    static func typed(in text: String, bots: [Bot]) -> (id: String, text: String)? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // "Trip planner" goes before "Trip".
        for bot in bots.sorted(by: { $0.name.count > $1.name.count }) {
            let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive]
            guard let name = clean.range(of: "@" + bot.name, options: options) else { continue }
            let rest = clean[name.upperBound...]
            if let next = rest.first, next.isLetter || next.isNumber { continue }
            return (bot.id, rest.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:"))))
        }
        return nil
    }
}

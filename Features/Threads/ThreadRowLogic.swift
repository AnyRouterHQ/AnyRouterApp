import Foundation

/// What a chat row says about the chat, read from its messages.
enum ThreadRowLogic {
    struct Summary: Equatable {
        /// The newest message as one line of plain text. Nil while the chat has no text.
        var preview: String?
        /// The model that wrote the newest reply, else the one picked for the chat.
        var modelID: String?
        /// Nil when no reply stored a name.
        var modelName: String?
    }

    static let previewLength = 160

    static func summary(of thread: ThreadRecord) -> Summary {
        let newestFirst = thread.messages.filter { $0.role != .system }.sorted { $0.createdAt > $1.createdAt }
        var summary = Summary(modelID: thread.modelID)
        for message in newestFirst {
            if let title = message.automaticTitle {
                summary.preview = title
                break
            }
            let text = message.role == .user ? oneLine(message.content.prefix(previewLength)) : plainLine(message.plainContent)
            if text.isEmpty { continue }
            summary.preview = message.role == .user ? String(localized: "You: \(text)") : text
            break
        }
        if let reply = newestFirst.first(where: { $0.role == .assistant && $0.modelID != nil }) {
            summary.modelID = reply.modelID
            summary.modelName = reply.modelName
        }
        return summary
    }

    /// The start of a reply as one line, without its Markdown marks: headings, list and quote marks, fences, rules, bold,
    /// code ticks and link addresses.
    static func plainLine(_ markdown: String) -> String {
        var line = ""
        for source in markdown.split(whereSeparator: \.isNewline) {
            if line.count >= previewLength { break }
            let text = withoutInlineMarks(withoutBlockMark(source.prefix(previewLength * 2)))
            if !text.isEmpty { line += line.isEmpty ? text : " " + text }
        }
        return String(line.prefix(previewLength))
    }

    /// The word "Bot" tells a bot's chat from a plain one, on screen and in VoiceOver. The chat starts out titled with the
    /// bot's name, which is then not said twice.
    static func botLabel(_ badge: AgentBadge?, title: String) -> String? {
        badge.map { $0.name == title ? String(localized: "Bot") : String(localized: "Bot \($0.name)") }
    }

    /// The line after the date. `needsYou`: the reply waits for an answer about a tool.
    static func line(needsYou: Bool = false, bot: String?, text: String?) -> String? {
        let parts = [needsYou ? waiting : nil, bot, text].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What VoiceOver reads after the title.
    static func spokenDetails(
        date: String, isPinned: Bool, needsYou: Bool = false, agent: String? = nil, preview: String?, modelName: String?
    ) -> String {
        let parts: [String?] = [needsYou ? waiting : nil, date, isPinned ? String(localized: "Pinned") : nil, agent, preview, modelName]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private static var waiting: String { String(localized: "Needs you") }

    private static func oneLine(_ text: some StringProtocol) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func withoutBlockMark(_ source: Substring) -> Substring {
        let line = source.drop(while: \.isWhitespace)
        if line.hasPrefix("```") || line.hasPrefix("~~~") { return "" }
        // A rule, or the row of dashes under a table's header.
        if line.allSatisfy({ "-*_|: ".contains($0) }) { return "" }
        let heading = line.drop(while: { $0 == "#" })
        if heading.first == " " { return heading.dropFirst() }
        for mark in ["> ", "- ", "* ", "+ "] where line.hasPrefix(mark) { return line.dropFirst(mark.count) }
        return line
    }

    private static func withoutInlineMarks(_ line: Substring) -> String {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        let text = MarkdownEmphasis.repair(String(line))
        guard let parsed = try? AttributedString(markdown: text, options: options) else { return oneLine(line) }
        return oneLine(String(parsed.characters))
    }
}

/// Row summaries by chat, kept until the chat's `updatedAt` moves. Without it the row of a chat whose reply is streaming
/// would read every message of the chat again for each piece of text.
@MainActor
final class ThreadSummaries {
    private var stored: [UUID: (updatedAt: Date, summary: ThreadRowLogic.Summary)] = [:]

    func summary(of thread: ThreadRecord) -> ThreadRowLogic.Summary {
        if let known = stored[thread.id], known.updatedAt == thread.updatedAt { return known.summary }
        let summary = ThreadRowLogic.summary(of: thread)
        // A chat without text yet is read again, so its first message shows as soon as it is sent.
        if summary.preview != nil { stored[thread.id] = (thread.updatedAt, summary) }
        return summary
    }
}

import Foundation

/// A stretch of a chat folded into a short summary, so the chat can go on in a small context window. The messages
/// stay in the chat and on screen above the divider; only what is sent to the model changes.
struct Compaction: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var lastMessageID: UUID
    var summary: String
    var droppedCount: Int
    var createdAt: Date
    /// What was folded had text in it that is neither the user's nor the app's (`OutsideText`). Nil in a summary stored
    /// before this was noted.
    var readOutside: Bool?
    /// How full the window was before and after. Nil when the model does not say its window, and in an older summary.
    var usedBefore: Double?
    var usedAfter: Double?

    var mayHoldOutsideText: Bool { readOutside ?? true }
}

struct CompactionPlan: Equatable {
    var messages: [ModelMessage]
    var lastMessageID: UUID
    var previousSummary: String?
    var previousDropped: Int
    var previousMayHoldOutsideText = false
}

enum CompactionLogic {
    private static let fullNeedle = 0.8
    static let keepRecentAutomatic = 4
    static let keepRecentManual = 2
    static let minimumToFold = 2
    static let summaryTokens = 400
    static let maxSummaryCharacters = 3_000
    static let maxMessageCharacters = 6_000
    static let defaultWindow = 8_192

    static let summarizerPrompt = """
        You shorten a conversation so it can continue with less text. Write brief plain sentences or short bullets. \
        Keep names, numbers, decisions, file names, open questions and what the user prefers. Add nothing new. \
        Reply with the summary only.
        """

    /// Cloud models summarize under fixed headings (agent design 3.5); a 4k on-device window cannot spare the headings.
    static let structuredSummarizerPrompt = """
        You shorten a conversation so it can continue with less text. Write the summary under these headings, each with \
        brief plain lines, and leave out a heading when nothing belongs under it: Goal, Constraints and preferences, \
        Progress, Key decisions, Next steps, Critical context. Keep names, numbers, file names and open questions. \
        Add nothing new. Reply with the summary only.
        """

    /// The room a model has for one chat, in tokens. A local model is held to what the device can run (`FitPlanner`),
    /// not to the length it was trained for. Nil when the model does not say.
    /// MLX's KV cache size for a model: its compaction window, so the two are one number and nothing rotates out before
    /// the chat compacts. 4,096 when the model says nothing.
    static func mlxKVSize(for model: ModelDescriptor) -> Int {
        window(for: model) ?? 4096
    }

    static func window(for model: ModelDescriptor) -> Int? {
        guard let length = model.contextLength, length > 0 else { return nil }
        switch model.source {
        case .gguf, .mlx: return min(length, FitPlanner.maxContext)
        default: return length
        }
    }

    /// The compaction that applies, and the messages after the one it ends at. A compaction whose last message is gone
    /// from the chat does not apply, and everything is sent.
    static func live(messages: [ModelMessage], compaction: Compaction?) -> (applied: Compaction?, messages: [ModelMessage]) {
        guard let compaction, let index = messages.firstIndex(where: { $0.id == compaction.lastMessageID }) else {
            return (nil, messages)
        }
        return (compaction, Array(messages[(index + 1)...]))
    }

    static func context(messages: [ModelMessage], compaction: Compaction?) -> (summary: String?, messages: [ModelMessage]) {
        let result = live(messages: messages, compaction: compaction)
        return (result.applied?.summary, result.messages)
    }

    static func contextFraction(used: Int, window: Int?) -> Double? {
        guard let window, window > 0 else { return nil }
        return Double(used) / Double(window)
    }

    static func meter(fraction: Double) -> (text: String, symbol: String) {
        let used = percent(fraction)
        let needle: String
        if fraction < 0.2 {
            needle = "0percent"
        } else if fraction < 0.45 {
            needle = "33percent"
        } else if fraction < 0.6 {
            needle = "50percent"
        } else if fraction < fullNeedle {
            needle = "67percent"
        } else {
            needle = "100percent"
        }
        return (String(localized: "\(used)% of context used"), "gauge.with.dots.needle.\(needle)")
    }

    static func plan(messages: [ModelMessage], compaction: Compaction?, window: Int?, keepRecent: Int) -> CompactionPlan? {
        let (applied, remaining) = live(messages: messages, compaction: compaction)
        let candidates = remaining.dropLast(keepRecent)
        guard candidates.count >= minimumToFold else { return nil }
        let budget = (window ?? defaultWindow) / 2
        var used = 0
        var previousDropped = 0
        if let applied {
            used = TokenCountLogic.estimate(applied.summary)
            previousDropped = applied.droppedCount
        }
        var chosen: [ModelMessage] = []
        for message in candidates {
            let cost = TokenCountLogic.estimate(clipped(message)) + PromptAssembler.perMessageTokens
            if chosen.count >= minimumToFold, used + cost > budget { break }
            chosen.append(message)
            used += cost
        }
        return CompactionPlan(
            messages: chosen, lastMessageID: chosen[chosen.count - 1].id, previousSummary: applied?.summary,
            previousDropped: previousDropped, previousMayHoldOutsideText: applied?.mayHoldOutsideText == true)
    }

    static func request(for plan: CompactionPlan, structured: Bool = false) -> (system: String, messages: [ModelMessage]) {
        var text = ""
        if let previous = plan.previousSummary { text += "Summary so far:\n\(previous)\n\n" }
        text += "New messages:\n"
        for message in plan.messages {
            let speaker = message.role == .user ? "User" : "Assistant"
            text += "\(speaker): \(clipped(message))\n"
        }
        text += "\nWrite the updated summary."
        return (structured ? structuredSummarizerPrompt : summarizerPrompt, [ModelMessage(role: .user, content: text)])
    }

    static func summary(of plan: CompactionPlan, by model: any ChatModel, structured: Bool) async -> String? {
        let ask = request(for: plan, structured: structured)
        var settings = GenerationParams()
        settings.temperature = 0.2
        settings.maxTokens = summaryTokens
        var splitter = ReasoningSplitter()
        var text = ""
        do {
            // A stopped task ends the stream; the check after the loop drops what came before.
            for try await part in model.stream(ModelRequest(prompt: ModelPrompt(system: ask.system, messages: ask.messages), settings: settings)) {
                if case .text(let piece) = part { text += splitter.feed(piece).text }
            }
        } catch {
            return nil
        }
        text += splitter.finish().text
        return Task.isCancelled ? nil : cleanSummary(text)
    }

    static func cleanSummary(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxSummaryCharacters))
    }

    static func record(summary: String, plan: CompactionPlan, readOutside: Bool, now: Date) -> Compaction {
        Compaction(
            lastMessageID: plan.lastMessageID, summary: summary,
            droppedCount: plan.previousDropped + plan.messages.count, createdAt: now, readOutside: readOutside)
    }

    static func title(droppedCount: Int) -> String {
        droppedCount == 1
            ? String(localized: "1 message is now a short note") : String(localized: "\(droppedCount) messages are now a short note")
    }

    /// Nil when it is not known, and when the note freed too little to show.
    static func change(_ compaction: Compaction) -> String? {
        guard let before = compaction.usedBefore.map(percent), let after = compaction.usedAfter.map(percent), after < before else { return nil }
        return String(localized: "Context: \(before)% before, \(after)% now")
    }

    /// A compaction is news until the next question is sent.
    static func isNews(_ compaction: Compaction, lastQuestion: Date?) -> Bool {
        lastQuestion.map { $0 <= compaction.createdAt } ?? true
    }

    /// A cloud chat is compacted long before its window is full, so a low number would only confuse.
    static func notice(fraction: Double?) -> String {
        guard let fraction, fraction >= 0.6 else { return String(localized: "This chat is long. I will compact it before the next answer.") }
        return String(localized: "This chat is \(percent(fraction))% full. I will compact it before the next answer.")
    }

    private static func percent(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }

    static func subtitle(droppedCount: Int) -> String {
        droppedCount == 1
            ? String(localized: "1 earlier message shortened")
            : String(localized: "\(droppedCount) earlier messages shortened")
    }

    private static func clipped(_ message: ModelMessage) -> String {
        let text = message.withCardsAsText.content
        return text.count > maxMessageCharacters ? String(text.prefix(maxMessageCharacters)) + "…" : text
    }
}

import Foundation

enum PasteOfferLogic {
    /// A change to the composer that adds at least this many characters at once is a paste. Typing, autocorrect and
    /// predictive text add a word at a time.
    static let minInserted = 24

    static func pastedText(from old: String, to new: String) -> String? {
        let before = Array(old), after = Array(new)
        guard after.count - before.count >= minInserted else { return nil }
        var head = 0
        while head < before.count, before[head] == after[head] { head += 1 }
        var tail = 0
        while tail < before.count - head, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
        guard head + tail == before.count else { return nil }
        let inserted = String(after[head..<(after.count - tail)])
        guard inserted.trimmingCharacters(in: .whitespacesAndNewlines).count >= minInserted else { return nil }
        return inserted
    }

    static func apply(_ preset: PromptPreset, to input: String) -> String {
        InboundChatLogic.composerText(preset: preset, text: input)
    }

    /// A preset whose prompt ends in a line break ("Text:\n") expects the text right after it. Settings lists these first.
    static func takesText(_ preset: PromptPreset) -> Bool { preset.prompt.hasSuffix("\n") }
}

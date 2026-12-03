import Foundation
import Testing
@testable import AnyRouter

/// A tap on a suggested fill replaces the selected blank, so the person does not delete and type. Only the built-in
/// presets have fills, at most three each.
@MainActor
struct ComposerPlaceholderChoicesTests {
    @Test func aBlankHasUpToThreeFills() {
        let fills = ComposerPlaceholderChoices.choices(for: "explain-simply", placeholder: "[a topic]")
        #expect(fills == ["Swift concurrency", "Vietnamese history", "Personal finance"])
    }

    @Test func theBracketsAreOptional() {
        #expect(ComposerPlaceholderChoices.choices(for: "explain-simply", placeholder: "a topic").count == 3)
    }

    @Test func anUnknownPresetOrBlankHasNone() {
        #expect(ComposerPlaceholderChoices.choices(for: "my-own", placeholder: "[a topic]").isEmpty)
        #expect(ComposerPlaceholderChoices.choices(for: "explain-simply", placeholder: "[something else]").isEmpty)
    }

    /// A fill must never make the composer offer a blank that the prompt does not have, or miss one it has.
    @Test @MainActor func everyBlankOfABuiltInPromptHasFills() throws {
        let presets = try PresetStore.bundled(bundle: Bundle(for: PresetStore.self))
        var checked = 0
        for preset in presets {
            var text = preset.prompt
            var blank = ComposerSuggestionLogic.placeholderRange(in: text)
            while let range = blank {
                let fills = ComposerPlaceholderChoices.choices(for: preset.id, placeholder: String(text[range]))
                // The one blank the person must write themselves has no fill.
                if preset.id != "write-professionally" {
                    #expect(!fills.isEmpty && fills.count <= 3, "\(preset.id) \(text[range])")
                }
                checked += 1
                let next = ComposerPlaceholderChoices.fill(fills.first ?? "text", in: text, replacing: range)
                text = next.text
                blank = next.next
            }
        }
        #expect(checked >= 8)
    }

    @Test func aTapReplacesTheBlankAndSelectsTheNextOne() throws {
        let text = "Start at [8:00] and finish by [18:00]."
        let first = try #require(ComposerSuggestionLogic.placeholderRange(in: text))
        let step = ComposerPlaceholderChoices.fill("7:00", in: text, replacing: first)
        #expect(step.text == "Start at 7:00 and finish by [18:00].")
        let next = try #require(step.next)
        #expect(step.text[next] == "[18:00]")
        let last = ComposerPlaceholderChoices.fill("20:00", in: step.text, replacing: next)
        #expect(last.text == "Start at 7:00 and finish by 20:00.")
        #expect(last.next == nil)
    }

    @Test func aFillNeverSelectsABlankBeforeIt() throws {
        let text = "[a] then [b]"
        let second = try #require(text.range(of: "[b]"))
        #expect(ComposerPlaceholderChoices.fill("x", in: text, replacing: second).next == nil)
    }
}

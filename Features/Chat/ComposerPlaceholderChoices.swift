import SwiftUI

/// Up to three suggested fills for a preset's blank ("[a topic]"), so a tap replaces the selected text instead of
/// deleting it and typing. Only the built-in presets have them; a blank the person wrote has none.
enum ComposerPlaceholderChoices {
    static let maxChoices = 3

    /// Preset id, then the blank's words without the brackets.
    private static let table: [String: [String: [String]]] = [
        "surprise-me": [
            "a topic you like, or anything": ["The deep ocean", "Ancient Rome", "Human memory"],
        ],
        "plan-day": [
            "your tasks, meetings and errands": ["Work, gym and groceries", "Study, a call and laundry", "Meetings and a long email list"],
            "8:00": ["7:00", "8:00", "9:00"],
            "18:00": ["17:00", "18:00", "20:00"],
        ],
        "spanish-week": [
            "beginner, intermediate or advanced": ["beginner", "intermediate", "advanced"],
            "30 minutes": ["15 minutes", "30 minutes", "1 hour"],
        ],
        "explain-simply": [
            "a topic": ["Swift concurrency", "Vietnamese history", "Personal finance"],
        ],
        "brainstorm": [
            "what you need ideas for": ["Names for a coffee shop", "Birthday gift ideas", "Weekend trips"],
        ],
        "research-web": [
            "a topic": ["Solid-state batteries", "Intermittent fasting", "The Mekong Delta"],
        ],
        "compare-products": [
            "two products": ["Two e-readers", "iPhone 17 and Pixel 10", "Two robot vacuums"],
        ],
        "plan-trip": [
            "a weekend trip": ["a weekend trip to Hanoi", "a weekend in Lisbon", "a day trip to Kyoto"],
        ],
        "build-page": [
            "what it should do": ["A tip calculator", "A countdown timer", "A to-do list"],
        ],
    ]

    /// The fills for a blank, in order. `placeholder` is the selected text, with or without its square brackets.
    static func choices(for presetID: String, placeholder: String) -> [String] {
        let words = placeholder.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return Array((table[presetID]?[words] ?? []).prefix(maxChoices))
    }

    /// The text with `choice` in place of the blank, and the next blank after it, if the prompt has one.
    static func fill(_ choice: String, in text: String, replacing blank: Range<String.Index>) -> (text: String, next: Range<String.Index>?) {
        let filled = text.replacingCharacters(in: blank, with: choice)
        let tailStart = filled.index(filled.startIndex, offsetBy: text.distance(from: text.startIndex, to: blank.lowerBound) + choice.count)
        let tail = String(filled[tailStart...])
        guard let found = ComposerSuggestionLogic.placeholderRange(in: tail) else { return (filled, nil) }
        let lower = filled.index(tailStart, offsetBy: tail.distance(from: tail.startIndex, to: found.lowerBound))
        let upper = filled.index(tailStart, offsetBy: tail.distance(from: tail.startIndex, to: found.upperBound))
        return (filled, lower..<upper)
    }
}

/// The row of fills over the composer while a blank is selected: stock bordered capsule buttons, in the place the
/// suggestion chips take. `ComposerSuggestionLogic` decides when it shows.
struct ComposerFillRow: View {
    let choices: [String]
    var onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                    Button { onPick(choice) } label: {
                        Text(choice).lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("composer.suggestion.fill.\(index)")
                }
            }
        }
        .contentMargins(.leading, ARTheme.pagePadding, for: .scrollContent)
        .padding(.leading, -ARTheme.pagePadding)
        .scrollEdgeEffectHidden(true, for: .all)
        .accessibilityIdentifier("composer.suggestions")
    }
}

import SwiftUI

enum ComposerPlaceholderChoices {
    static let maxChoices = 3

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

    static func choices(for presetID: String, placeholder: String) -> [String] {
        let words = placeholder.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return Array((table[presetID]?[words] ?? []).prefix(maxChoices))
    }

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
        .contentMargins(.horizontal, ARTheme.pagePadding, for: .scrollContent)
        .padding(.horizontal, -ARTheme.pagePadding)
        .scrollEdgeEffectHidden(true, for: .all)
        .accessibilityIdentifier("composer.suggestions")
    }
}

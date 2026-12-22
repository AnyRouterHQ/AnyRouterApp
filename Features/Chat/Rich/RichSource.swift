import Foundation

/// Whether the numbers of a card are really from the tool result it names. No card may look sourced when it is not: the
/// model only names the result, and the line under the card is written here.
enum RichSource {
    enum Verdict: Equatable {
        /// The card names no source, or has no number that could prove one. It shows without a source line.
        case unnamed
        /// Every number is in the answer of this step.
        case proven(ToolStep)
        /// The card names a result that is not there, or that does not have its numbers. It shows as text.
        case wrong
    }

    /// `steps`: the tool calls of the reply the card is in. A model often knows only the name of the tool, so a source is the
    /// id of a call or the name of its tool.
    static func check(_ card: RichCard, against steps: [ToolStep]) -> Verdict {
        guard let source = card.source else { return .unnamed }
        let named = steps.flatMap(ReplySources.flattened).filter { step in
            (step.call.id == source || step.call.name == source) && step.result.map { !$0.isError } == true
        }
        guard !named.isEmpty else { return .wrong }
        let needed = card.words.flatMap(numbers)
        guard !needed.isEmpty else { return .unnamed }
        for step in named {
            let known = numbers(in: step.result?.text ?? "").reduce(into: Set<Double>()) { $0.formUnion($1) }
            if needed.allSatisfy({ !$0.isDisjoint(with: known) }) { return .proven(step) }
        }
        return .wrong
    }

    /// The pages of a digest as the search results of the reply have them, in the order of the model. Nil when one is not
    /// there: the model made it up, or repeats an address it read somewhere else.
    static func articles(_ picked: [RichCard.Article], in steps: [ToolStep]) -> [ReplyFooter.Source]? {
        let known = ReplySources.extract(from: steps)
        let found = picked.compactMap { article in
            ReplyFooter.Source(title: "", link: article.link).flatMap { page in known.first { $0.id == page.id } }
        }
        return found.count == picked.count ? found : nil
    }

    /// The numbers in a text, each with the values it can mean: "1,234" is 1234 in one country and 1.234 in another.
    static func numbers(in text: String) -> [Set<Double>] {
        let characters = Array(text)
        var found: [Set<Double>] = []
        var index = 0
        while index < characters.count {
            guard characters[index].isNumeral else {
                index += 1
                continue
            }
            let start = index
            while index < characters.count, characters[index].isNumeral
                || (".,".contains(characters[index]) && index + 1 < characters.count && characters[index + 1].isNumeral) { index += 1 }
            // A minus right after a word or a number is a hyphen: "2026-05", "A-7".
            let isNegative = start > 0 && "-−".contains(characters[start - 1])
                && (start == 1 || !(characters[start - 2].isNumber || characters[start - 2].isLetter))
            let values = meanings(String(characters[start..<index]))
            found += isNegative ? values.map { Set($0.map { -$0 }) } : values
        }
        return found
    }

    /// One number, or its parts when it is none, such as a date with points.
    private static func meanings(_ token: String) -> [Set<Double>] {
        let marks = token.filter { ".,".contains($0) }
        let groups = token.split(whereSeparator: { ".,".contains($0) }).map(String.init)
        guard let last = marks.last else { return [value(token)] }
        let joined = value(groups.joined())
        let decimal = value(groups.dropLast().joined() + "." + groups[groups.count - 1])
        let isGrouped = groups[0].count <= 3 && groups.dropFirst().allSatisfy { $0.count == 3 }
        if marks.count == 1 { return [isGrouped ? joined.union(decimal) : decimal] }
        if Set(marks).count == 1 { return isGrouped ? [joined] : groups.map(value) }
        // "1.234,5": the last mark is the decimal one, and it is there once.
        let isDecimal = marks.dropLast().allSatisfy { $0 != last } && groups[0].count <= 3
            && groups.dropFirst().dropLast().allSatisfy { $0.count == 3 }
        return isDecimal ? [decimal] : groups.map(value)
    }

    private static func value(_ digits: String) -> Set<Double> { Double(digits).map { [$0] } ?? [] }

    /// "example.com, 1:38 PM": the site the numbers are from, or the tool, and when it was asked.
    static func line(for step: ToolStep, at date: Date?) -> String {
        var hosts: [String] = []
        for source in ReplySources.extract(from: [step]) where !hosts.contains(source.host) { hosts.append(source.host) }
        let name = hosts.isEmpty ? ToolRowLogic.displayName(for: step.call.name) : hosts.prefix(2).joined(separator: ", ")
        let more = hosts.count > 2 ? String(localized: "\(hosts.count - 2) more") : nil
        return [name, more, date?.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: ", ")
    }
}

private extension Character {
    /// ASCII only: the numbers of a tool's answer, and the ones a card can hold.
    var isNumeral: Bool { isASCII && isNumber }
}

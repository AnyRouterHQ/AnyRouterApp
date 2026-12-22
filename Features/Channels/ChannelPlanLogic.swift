import Foundation

/// Reads the plan of a lead: lines such as "B: find the opening hours", and "done" as the last one.
enum ChannelPlanLogic {
    struct Part: Equatable, Sendable {
        /// The place of the owner among the members the lead was shown.
        var member: Int
        var instruction: String
    }

    static func letter(_ member: Int) -> String { String(UnicodeScalar(UInt8(65 + member))) }

    /// Nil when the plan cannot be used as it is: its end is missing, it names nobody the lead was shown, or it is too long.
    /// No parts means that the lead answers alone. Any other line is left out.
    static func parts(in answer: String, members: Int) -> [Part]? {
        let lines = answer.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        guard let last = lines.last, MemoryRecallLogic.words(String(last)) == ["done"] else { return nil }
        var parts: [Part] = []
        for line in lines.dropLast() {
            guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }), let named = member(in: line[..<colon]) else { continue }
            let text = line[line.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: "* \t"))
            guard named < members, !text.isEmpty, parts.count < ChannelLimits.parts else { return nil }
            parts.append(Part(member: named, instruction: String(text.prefix(ChannelLimits.instructionLength))))
        }
        return parts
    }

    /// One letter alone, also with a number or a list mark before it, or a name after it: "1. **B** (Writer)".
    private static func member(in head: Substring) -> Int? {
        let start = head.drop { !$0.isLetter }
        guard let letter = start.first?.uppercased().unicodeScalars.first, ("A"..."Z").contains(letter) else { return nil }
        let rest = start.dropFirst().drop { $0 == "*" || $0.isWhitespace }
        guard rest.prefix(1).allSatisfy({ "()[]\"“-–".contains($0) }) else { return nil }
        return Int(letter.value) - 65
    }
}

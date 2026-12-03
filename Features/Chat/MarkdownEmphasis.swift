import Foundation

/// Fixes bold that CommonMark refuses but a reader clearly meant. A `**` run opens bold only when it is left-flanking:
/// not before a space, and, when it is before punctuation, only after a space or punctuation. So `lễ**“tình nguyện”** (x)`
/// and `**Tên:**Giá` leave literal asterisks, which models writing Vietnamese or CJK text produce often. The run moves
/// across the punctuation next to it (`lễ“**tình nguyện”**`), so the words stay the same. A bold that is still open at
/// the end of its line (a streaming reply) gets its closing `**`, so the text shows bold while it arrives.
/// Code spans and fenced code are left alone.
enum MarkdownEmphasis {
    static func repair(_ markdown: String) -> String {
        guard markdown.contains("**") else { return markdown }
        var inFence = false
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let trimmed = line.drop(while: { $0 == " " })
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                return String(line)
            }
            return inFence ? String(line) : repairLine(Array(line))
        }
        return lines.joined(separator: "\n")
    }

    private static func repairLine(_ original: [Character]) -> String {
        var chars = original
        let found = runs(in: chars)
        guard !found.isEmpty else { return String(chars) }
        var index = 0
        while index + 1 < found.count {
            let (open, close) = (found[index], found[index + 1])
            if !isLeftFlanking(chars, open) { move(&chars, run: open, step: 1, limit: close, flanks: isLeftFlanking) }
            if !isRightFlanking(chars, close) { move(&chars, run: close, step: -1, limit: open + 2, flanks: isRightFlanking) }
            index += 2
        }
        if found.count % 2 == 1, let last = found.last {
            if isLeftFlanking(chars, last) {
                if chars.last == "*", chars[chars.count - 2] != "*" { chars.removeLast() }
                let end = chars.lastIndex(where: { !$0.isWhitespace }).map { $0 + 1 } ?? chars.count
                chars.insert(contentsOf: ["*", "*"], at: end)
            } else if !isRightFlanking(chars, last), chars[(last + 2)...].allSatisfy(\.isWhitespace) {
                chars.removeSubrange(last...(last + 1))
            }
        }
        return String(chars)
    }

    /// Moves the `**` at `run` across the punctuation next to it (`step` 1 is right, -1 is left) until it flanks the way it
    /// needs to. Leaves the line as it was when the next character is not punctuation, or is `limit` or beyond.
    private static func move(
        _ chars: inout [Character], run: Int, step: Int, limit: Int, flanks: ([Character], Int) -> Bool
    ) {
        var trial = chars
        var at = run
        while !flanks(trial, at) {
            let neighbor = step > 0 ? at + 2 : at - 1
            let inRange = step > 0 ? neighbor < limit : neighbor >= limit
            guard inRange, isPunctuation(trial[neighbor]), trial[neighbor] != "*" else { return }
            if step > 0 {
                trial.swapAt(at + 1, at + 2)
                trial.swapAt(at, at + 1)
            } else {
                trial.swapAt(at - 1, at)
                trial.swapAt(at, at + 1)
            }
            at += step
        }
        chars = trial
    }

    private static func runs(in chars: [Character]) -> [Int] {
        var found: [Int] = []
        var index = 0
        while index < chars.count {
            switch chars[index] {
            case "\\": index += 2
            case "`":
                let length = chars[index...].prefix(while: { $0 == "`" }).count
                if let close = closing(of: length, in: chars, from: index + length) { index = close + length } else { index += length }
            case "*":
                let length = chars[index...].prefix(while: { $0 == "*" }).count
                if length == 2 { found.append(index) }
                index += length
            default: index += 1
            }
        }
        return found
    }

    private static func closing(of length: Int, in chars: [Character], from start: Int) -> Int? {
        var index = start
        while index < chars.count {
            if chars[index] == "`" {
                let run = chars[index...].prefix(while: { $0 == "`" }).count
                if run == length { return index }
                index += run
            } else { index += 1 }
        }
        return nil
    }

    private static func isLeftFlanking(_ chars: [Character], _ run: Int) -> Bool {
        let (before, after) = neighbors(chars, run)
        guard !isSpace(after) else { return false }
        return !isPunctuation(after) || isSpace(before) || isPunctuation(before)
    }

    private static func isRightFlanking(_ chars: [Character], _ run: Int) -> Bool {
        let (before, after) = neighbors(chars, run)
        guard !isSpace(before) else { return false }
        return !isPunctuation(before) || isSpace(after) || isPunctuation(after)
    }

    private static func neighbors(_ chars: [Character], _ run: Int) -> (before: Character?, after: Character?) {
        (run > 0 ? chars[run - 1] : nil, run + 2 < chars.count ? chars[run + 2] : nil)
    }

    private static func isSpace(_ character: Character?) -> Bool { character?.isWhitespace ?? true }

    private static func isPunctuation(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.unicodeScalars.allSatisfy {
            CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0)
        }
    }
}

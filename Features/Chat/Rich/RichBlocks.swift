import Foundation

/// Finds the cards among a reply's blocks and reads them, also while they arrive. A block with a block after it never
/// changes again (`MarkdownBlocks`), so a finished card is read once.
enum RichBlocks {
    enum Reading: Equatable {
        /// `isWhole: false`: the block is still arriving, and the card holds what is there so far.
        case card(RichCard, isWhole: Bool)
        /// The block started and does not say yet what it is.
        case waiting
        /// Markdown, for a block that is no card.
        case text(String)
    }

    private static let name = "card"

    /// `MarkdownBlocks.split`, with each card in a block of its own: models often leave out the blank line around it.
    /// The cards past `RichLimits.cards` are blocks of text.
    static func split(_ reply: String) -> [String] {
        let blocks = MarkdownBlocks.split(reply)
        guard blocks.contains(where: { $0.contains(name) }) else { return blocks }
        var cards = 0
        return blocks.flatMap(separated).map { block -> String in
            guard let source = fenced(block) else { return block }
            cards += 1
            return cards > RichLimits.cards ? text(of: source.json) : block
        }
    }

    static func isCard(_ block: String) -> Bool { fenced(block) != nil || tasks(in: block) != nil }

    /// `isLive`: the reply is still being written.
    static func read(_ block: String, isLive: Bool) -> Reading {
        guard let source = fenced(block) else {
            if let checks = tasks(in: block) { return .card(RichCard(title: nil, content: .checklist(checks)), isWhole: true) }
            return .text(block)
        }
        if source.isClosed, let card = RichCard.decode(source.json) { return .card(card, isWhole: true) }
        if source.isClosed || !isLive { return .text(text(of: source.json)) }
        let parts = arrived(source.json)
        for part in parts {
            if let card = RichCard.decode(part, isWhole: false) { return .card(card, isWhole: false) }
        }
        // It names its kind and is no card, now or when it is whole.
        if parts.contains(where: { RichCard.kindName(in: $0) != nil }) { return .text(text(of: source.json)) }
        let start = source.json.first { !$0.isWhitespace }
        return start == nil || start == "{" ? .waiting : .text(source.json)
    }

    /// The reply with its cards as Markdown, for what only takes text: Copy, Share, Read Aloud, the chat list, a notification.
    static func markdown(_ reply: String) -> String {
        guard reply.contains(name) else { return reply }
        let blocks = split(reply)
        guard blocks.contains(where: { fenced($0) != nil }) else { return reply }
        return blocks.map { block -> String in
            guard let source = fenced(block) else { return block }
            return words(of: source.json)
        }.joined(separator: "\n\n")
    }

    private static func words(of json: String) -> String { RichCard.decode(json)?.text ?? text(of: json) }

    /// The reply with the words of its cards, for a voice that reads along. A card that is still arriving is left out until
    /// it is whole, and so is a line that may become a fence. What was there once stays, so that nothing is read twice.
    static func spoken(_ reply: String, isLive: Bool) -> String {
        let lines = reply.split(separator: "\n", omittingEmptySubsequences: false)
        var spoken = ""
        var fence: Character?
        var card: [Substring]?
        var cards = 0
        func endCard() {
            guard let json = card?.joined(separator: "\n") else { return }
            cards += 1
            spoken += cards > RichLimits.cards ? text(of: json) : words(of: json)
            card = nil
        }
        for (index, line) in lines.enumerated() {
            let isHeld = isLive && index == lines.count - 1 && mayBecomeFence(line)
            let mark = isHeld ? nil : fenceMark(line)
            if card != nil {
                if mark == fence { endCard() } else { card?.append(line) }
                if card == nil { fence = nil }
                continue
            }
            if index > 0 { spoken += "\n" }
            if isHeld { continue }
            if fence == nil {
                fence = mark
                if mark != nil, opensCard(line) {
                    card = []
                    continue
                }
            } else if mark == fence {
                fence = nil
            }
            spoken += line
        }
        if !isLive { endCard() }
        return spoken
    }

    private static func mayBecomeFence(_ line: Substring) -> Bool {
        let text = line.drop(while: { $0 == " " })
        guard let first = text.first else { return true }
        return (first == "`" || first == "~") && text.prefix(3).allSatisfy { $0 == first }
    }

    // MARK: Fences

    private static func separated(_ block: String) -> [String] {
        guard block.contains(name) else { return [block] }
        var parts: [String] = []
        var lines: [Substring] = []
        var fence: Character?
        var isCard = false
        func end() {
            // Only blank lines between two cards are no block.
            if lines.contains(where: { !$0.allSatisfy(\.isWhitespace) }) { parts.append(lines.joined(separator: "\n")) }
            lines = []
        }
        for line in block.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let mark = fenceMark(line) else {
                lines.append(line)
                continue
            }
            if fence == nil {
                fence = mark
                isCard = opensCard(line)
                if isCard { end() }
                lines.append(line)
            } else {
                lines.append(line)
                guard fence == mark else { continue }
                fence = nil
                if isCard { end() }
                isCard = false
            }
        }
        end()
        return parts
    }

    private static func fenced(_ block: String) -> (json: String, isClosed: Bool)? {
        guard block.contains(name) else { return nil }
        var lines = block.split(separator: "\n", omittingEmptySubsequences: false)
        let first = lines.removeFirst()
        guard let open = fenceMark(first), opensCard(first) else { return nil }
        let isClosed = lines.last.flatMap(fenceMark) == open
        if isClosed { lines.removeLast() }
        return (lines.joined(separator: "\n"), isClosed)
    }

    /// The same rule as `MarkdownBlocks`: three marks open a fence, and three of the same close it.
    private static func fenceMark(_ line: Substring) -> Character? {
        let text = line.drop(while: { $0 == " " })
        guard let first = text.first, first == "`" || first == "~", text.prefix(3) == String(repeating: first, count: 3) else { return nil }
        return first
    }

    private static func opensCard(_ line: Substring) -> Bool {
        line.drop(while: { $0 == " " }).drop(while: { $0 == "`" || $0 == "~" })
            .trimmingCharacters(in: .whitespaces) == name
    }

    // MARK: Task lists

    /// A Markdown list made only of tasks ("- [ ] Passport") is a checklist too, so a model that was told nothing about
    /// cards makes one. A task with a link stays in Markdown, where the link opens.
    private static func tasks(in block: String) -> [RichCard.Check]? {
        guard let start = block.first(where: { !$0.isWhitespace }), "-*+".contains(start) else { return nil }
        let lines = block.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
        guard let first = lines.first, task(first) != nil, lines.count <= RichLimits.checks.upperBound, !block.contains("](") else { return nil }
        var checks: [RichCard.Check] = []
        for (index, line) in lines.enumerated() {
            if let check = task(line) {
                checks.append(check)
            } else if index < lines.count - 1 || !["- [ ] ", "- [x] ", "* [ ] ", "* [x] "].contains(where: { $0.hasPrefix(line) }) {
                return nil
            }
        }
        return checks
    }

    private static func task(_ line: Substring) -> RichCard.Check? {
        guard let bullet = line.first, "-*+".contains(bullet) else { return nil }
        let box = line.dropFirst()
        let isDone = [" [x] ", " [X] "].contains(where: { box.hasPrefix($0) })
        guard isDone || box.hasPrefix(" [ ] ") else { return nil }
        let label = RichText.plain(String(box.dropFirst(5)))
        guard !label.isEmpty, label.count <= RichLimits.value else { return nil }
        return RichCard.Check(text: label, isDone: isDone)
    }

    // MARK: A block that is still arriving

    /// The part of a block that has arrived, as whole JSON: open objects and arrays are closed, and a value that is still
    /// arriving is left out. The `text` of the card itself is the
    /// exception, tried first: a long draft shows while it is written.
    private static func arrived(_ json: String) -> [String] {
        let bytes = Array(json.utf8)
        var closers: [UInt8] = []
        var cut: (end: Int, closers: [UInt8]) = (0, [])
        var string: Int?
        var last = 0..<0
        var key = 0..<0
        var expectsKey = false
        var escape: Int?
        for (index, byte) in bytes.enumerated() {
            if let start = string {
                if let at = escape, index == at + 1 { continue }
                if byte == UInt8(ascii: "\\") {
                    escape = index
                } else if byte == UInt8(ascii: "\"") {
                    string = nil
                    last = start..<index
                    if !expectsKey { cut = (index + 1, closers) }
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): string = index + 1
            case UInt8(ascii: ":"):
                key = last
                expectsKey = false
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                closers.append(byte == UInt8(ascii: "{") ? UInt8(ascii: "}") : UInt8(ascii: "]"))
                cut = (index + 1, closers)
                expectsKey = byte == UInt8(ascii: "{")
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard closers.popLast() == byte else { return [] }
                cut = (index + 1, closers)
            case UInt8(ascii: ","):
                cut = (index, closers)
                expectsKey = closers.last == UInt8(ascii: "}")
            default: break
            }
        }
        func closed(_ end: Int, _ closers: [UInt8], quoted: Bool) -> String {
            var part = Array(bytes[..<end])
            if quoted { part.append(UInt8(ascii: "\"")) }
            part.append(contentsOf: closers.reversed())
            return String(decoding: part, as: UTF8.self)
        }
        let whole = closed(cut.end, cut.closers, quoted: false)
        guard string != nil, !expectsKey, closers.count == 1, bytes[key].elementsEqual("text".utf8) else { return [whole] }
        // An escape that is cut in two ("\", "\u00") waits for its rest.
        var end = bytes.count
        if let at = escape {
            let length = at + 1 < end && bytes[at + 1] == UInt8(ascii: "u") ? 6 : 2
            if end - at < length { end = at }
        }
        return [closed(end, closers, quoted: true), whole]
    }

    // MARK: A block that is no card

    /// The words of a block that is broken, cut off or of an unknown kind, in order, without the JSON around them.
    /// "Dates: 12 to 15 May" is one line, like every pair of a label and its value.
    static func text(of json: String) -> String {
        let source = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source.hasPrefix("{") || source.hasPrefix("[") else { return source }
        let characters = Array(source)
        var lines: [String] = []
        var line: [String] = []
        var key: String?
        var index = 0
        func endLine() {
            if !line.isEmpty { lines.append(line.joined(separator: ": ")) }
            line = []
        }
        func add(_ value: String) {
            defer { key = nil }
            guard !["kind", "type", "v", "style", "source"].contains(key), !value.isEmpty else { return }
            if ["label", "value", "when", "time"].contains(key) || (key == "title" && !line.isEmpty) {
                line.append(value)
            } else {
                endLine()
                let isNamed = key != nil && !["title", "question", "text", "detail"].contains(key)
                lines.append(isNamed ? "\(key ?? ""): \(value)" : value)
            }
        }
        while index < characters.count {
            let character = characters[index]
            index += 1
            if character == "\"" {
                let value = string(in: characters, from: &index)
                var next = index
                while next < characters.count, characters[next].isWhitespace { next += 1 }
                if next < characters.count, characters[next] == ":" {
                    key = RichText.plain(value)
                    index = next + 1
                } else {
                    add(key == "text" ? RichText.withoutHiddenCharacters(value) : RichText.plain(value))
                }
            } else if "{}[]".contains(character) {
                endLine()
                key = nil
            } else if !character.isWhitespace, character != ",", character != ":" {
                let start = index - 1
                while index < characters.count, !",:{}[]\"".contains(characters[index]), !characters[index].isNewline { index += 1 }
                let word = String(characters[start..<index]).trimmingCharacters(in: .whitespaces)
                if index < characters.count, characters[index] == ":" {
                    key = word
                } else if !["null", "true", "false"].contains(word) {
                    add(word)
                }
            }
        }
        endLine()
        return lines.isEmpty ? source : lines.joined(separator: "\n\n")
    }

    /// The string that starts at `index`, which moves past its closing quote, or to the end when there is none.
    private static func string(in characters: [Character], from index: inout Int) -> String {
        let start = index
        while index < characters.count, characters[index] != "\"" { index += characters[index] == "\\" ? 2 : 1 }
        let end = min(index, characters.count)
        let raw = String(characters[start..<end])
        index = end + 1
        let quoted = Data("\"\(raw)\"".utf8)
        return (try? JSONDecoder().decode(String.self, from: quoted)) ?? raw
    }
}

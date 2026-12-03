import Foundation

/// A piece of a page's Markdown: plain Markdown, a formula inside a line, or a formula on its own.
enum PaperSpan: Equatable, Sendable {
    case text(String)
    case inline(String)
    case block(String)
}

/// A formula the page view draws, read back from one of the image links `renderable` wrote.
struct PaperFormula: Equatable, Sendable {
    var latex: String
    var isBlock: Bool
}

/// Finds the LaTeX in a page's Markdown and hands it to the page view as image links. It only moves text around:
/// nothing a page says is ever run.
enum PaperMathLogic {
    /// The link scheme of a formula. Any other image in a page is never loaded.
    static let scheme = "armath"

    /// The page cut into Markdown and formulas. `$...$` and `\(...\)` are formulas in a line, `$$...$$` and `\[...\]`
    /// stand alone. Code spans, code blocks and escaped dollars stay text, and so does money ("$5 and $10").
    static func spans(_ markdown: String) -> [PaperSpan] {
        var scan = PaperScan(markdown)
        return scan.run()
    }

    /// The same page with every formula written the one way the prompt asks for: `$...$` and `$$...$$`.
    static func canonical(_ markdown: String) -> String {
        spans(markdown).map { span in
            switch span {
            case .text(let text): text
            case .inline(let latex): "$\(latex)$"
            case .block(let latex): "$$\(latex)$$"
            }
        }.joined()
    }

    /// The Markdown the page view shows: each formula is an image link that carries its LaTeX. A formula alone on its
    /// line becomes its own paragraph, so it is laid out as a block.
    static func renderable(_ markdown: String) -> String {
        var page = ""
        for span in spans(markdown) {
            switch span {
            case .text(let text): page += text
            case .inline(let latex): page += link(latex, isBlock: false)
            case .block(let latex):
                page += startsLine(page) ? "\n\n" + link(latex, isBlock: true) + "\n\n" : link(latex, isBlock: true)
            }
        }
        return page
    }

    /// The formula behind an image link, or nil for any other link.
    static func formula(from url: URL?) -> PaperFormula? {
        guard let url, url.scheme == scheme, let kind = url.host(), kind == "b" || kind == "i" else { return nil }
        var base64 = url.lastPathComponent.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), let latex = String(data: data, encoding: .utf8), !latex.isEmpty else {
            return nil
        }
        return PaperFormula(latex: latex, isBlock: kind == "b")
    }

    /// Base64 with the URL alphabet and no padding, so the LaTeX survives a Markdown link whatever it holds.
    static func link(_ latex: String, isBlock: Bool) -> String {
        let payload = Data(latex.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "![Formula](\(scheme)://\(isBlock ? "b" : "i")/\(payload))"
    }

    /// Nothing but spaces since the last line break.
    private static func startsLine(_ text: String) -> Bool {
        for character in text.reversed() {
            if character.isNewline { return true }
            if !character.isWhitespace { return false }
        }
        return true
    }
}

/// One pass over the page's characters.
private struct PaperScan {
    let chars: [Character]
    var index = 0
    var text = ""
    var spans: [PaperSpan] = []

    init(_ markdown: String) {
        chars = Array(markdown)
    }

    mutating func run() -> [PaperSpan] {
        while index < chars.count {
            if index == 0 || chars[index - 1].isNewline, let open = fence(at: index) {
                copyFence(open)
                continue
            }
            switch chars[index] {
            case "`": copyCode()
            case "\\": backslash()
            case "$": dollar()
            default: copy(to: index + 1)
            }
        }
        flush()
        return spans
    }

    // MARK: Code

    /// The fence a line opens or closes: three or more backticks or tildes after at most three spaces.
    private func fence(at start: Int) -> (mark: Character, count: Int)? {
        var at = start
        while at < chars.count, at - start < 3, chars[at] == " " { at += 1 }
        guard at < chars.count, chars[at] == "`" || chars[at] == "~" else { return nil }
        let count = run(of: chars[at], at: at)
        return count >= 3 ? (chars[at], count) : nil
    }

    private mutating func copyFence(_ open: (mark: Character, count: Int)) {
        copyLine()
        while index < chars.count {
            if let close = fence(at: index), close.mark == open.mark, close.count >= open.count {
                copyLine()
                return
            }
            copyLine()
        }
    }

    private mutating func copyLine() {
        while index < chars.count {
            let character = chars[index]
            copy(to: index + 1)
            if character.isNewline { return }
        }
    }

    /// A code span closes with a run of backticks as long as the one that opened it.
    private mutating func copyCode() {
        let count = run(of: "`", at: index)
        var at = index + count
        while at < chars.count {
            let length = run(of: "`", at: at)
            if length == count {
                copy(to: at + length)
                return
            }
            at += max(length, 1)
        }
        copy(to: index + count)
    }

    // MARK: Formulas

    private mutating func backslash() {
        guard index + 1 < chars.count else {
            copy(to: index + 1)
            return
        }
        if chars[index + 1] == "(", let end = find("\\", ")", from: index + 2) {
            emit(isBlock: false, index + 2 ..< end, resume: end + 2)
        } else if chars[index + 1] == "[", let end = find("\\", "]", from: index + 2) {
            emit(isBlock: true, index + 2 ..< end, resume: end + 2)
        } else {
            copy(to: index + 2)
        }
    }

    private mutating func dollar() {
        if run(of: "$", at: index) >= 2 {
            if let end = find("$", "$", from: index + 2) {
                emit(isBlock: true, index + 2 ..< end, resume: end + 2)
            } else {
                copy(to: index + 2)
            }
        } else if let end = inlineEnd(from: index + 1) {
            emit(isBlock: false, index + 1 ..< end, resume: end + 1)
        } else {
            copy(to: index + 1)
        }
    }

    /// Where a formula that opened before `start` closes, by the usual rule: no space right after the opening dollar
    /// or right before the closing one, the closing one is not followed by a digit, and both are on one line.
    private func inlineEnd(from start: Int) -> Int? {
        guard start < chars.count, !chars[start].isWhitespace else { return nil }
        var at = start
        while at < chars.count, !chars[at].isNewline {
            if chars[at] == "\\" {
                at += 2
                continue
            }
            if chars[at] == "$" {
                let digitFollows = at + 1 < chars.count && chars[at + 1].isNumber
                return chars[at - 1].isWhitespace || digitFollows ? nil : at
            }
            at += 1
        }
        return nil
    }

    private mutating func emit(isBlock: Bool, _ body: Range<Int>, resume: Int) {
        let latex = String(chars[body]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !latex.isEmpty else {
            copy(to: resume)
            return
        }
        flush()
        spans.append(isBlock ? .block(latex) : .inline(latex))
        index = resume
    }

    // MARK: Moves

    private mutating func copy(to end: Int) {
        text.append(contentsOf: chars[index ..< end])
        index = end
    }

    private mutating func flush() {
        guard !text.isEmpty else { return }
        spans.append(.text(text))
        text = ""
    }

    private func run(of character: Character, at start: Int) -> Int {
        var count = 0
        while start + count < chars.count, chars[start + count] == character { count += 1 }
        return count
    }

    private func find(_ first: Character, _ second: Character, from start: Int) -> Int? {
        var at = start
        while at + 1 < chars.count {
            if chars[at] == first, chars[at + 1] == second { return at }
            at += 1
        }
        return nil
    }
}

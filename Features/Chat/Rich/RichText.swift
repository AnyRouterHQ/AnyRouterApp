import Foundation

/// The text of a card. It comes from a model, which may repeat a page it read, so nothing in it may act or mislead.
enum RichText {
    /// One line without Markdown marks. A link shows its address after its text, since the card does not open it.
    static func plain(_ text: String) -> String {
        var line = text
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if text.contains(where: { "*_`[<~\\".contains($0) }), let parsed = try? AttributedString(markdown: text, options: options) {
            line = ""
            var link: (url: URL, text: String)?
            func endLink() {
                if let link, link.url.absoluteString != link.text { line += " (\(link.url.absoluteString))" }
                link = nil
            }
            for run in parsed.runs {
                let shown = String(parsed[run.range].characters)
                if let url = run.link {
                    if link?.url != url { endLink() }
                    link = (url, (link?.text ?? "") + shown)
                } else {
                    endLink()
                }
                line += shown
            }
            endLink()
        }
        return withoutHiddenCharacters(line.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    /// Without the characters that change what a line seems to say: control characters, marks that turn the reading
    /// direction, and characters with no shape. The joiner inside an emoji or a Persian
    /// word stays, and so do the hidden letters that spell the flag of England, Scotland or Wales.
    static func withoutHiddenCharacters(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        var rest = text.unicodeScalars[...]
        while let scalar = rest.first {
            if scalar == blackFlag, let flag = flags.first(where: { rest.starts(with: $0) }) {
                kept.append(contentsOf: flag)
                rest = rest.dropFirst(flag.count)
            } else {
                if !isHidden(scalar) { kept.append(scalar) }
                rest = rest.dropFirst()
            }
        }
        return String(kept)
    }

    private static let blackFlag: Unicode.Scalar = "\u{1F3F4}"
    private static let flags = [
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}",
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F}",
    ].map(\.unicodeScalars)

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x09, 0x200C, 0x200D, 0xFE00...0xFE0F: false
        case 0x00...0x1F, 0x7F...0x9F: true
        default: scalar.properties.isDefaultIgnorableCodePoint
        }
    }
}

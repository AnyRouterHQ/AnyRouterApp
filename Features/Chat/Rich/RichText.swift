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
    /// direction, and spaces of no width. The joiner inside an emoji stays.
    static func withoutHiddenCharacters(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: text.unicodeScalars.filter { !isHidden($0) })
        return String(kept)
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x09: false
        case 0x00...0x1F, 0x7F...0x9F, 0x200B, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF: true
        default: false
        }
    }
}

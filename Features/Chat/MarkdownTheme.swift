import MarkdownUI
import SwiftUI
import UIKit

extension Theme {
    /// `selectableCells: false` for Paper: there the audit read a selectable one-letter cell as a target too small to
    /// hit (verify-ui 47259616201). Chat keeps table text selectable like the rest of a reply.
    @MainActor static func anyRouter(size: CGFloat, font: ReplyFont = .system, selectableCells: Bool = true) -> Theme {
        let key = ThemeKey(size: Int(size.rounded()), font: font, selectableCells: selectableCells)
        if let cached = themes[key] { return cached }
        let theme = make(size: CGFloat(key.size), font: font, selectableCells: selectableCells)
        themes[key] = theme
        return theme
    }

    private struct ThemeKey: Hashable {
        let size: Int
        let font: ReplyFont
        let selectableCells: Bool
    }

    @MainActor private static var themes: [ThemeKey: Theme] = [:]

    @MainActor private static func make(size: CGFloat, font: ReplyFont, selectableCells: Bool) -> Theme {
        Theme()
            .text {
                FontFamily(.system(font.design))
                ForegroundColor(.primary)
                FontSize(size)
            }
            .code {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.88))
                BackgroundColor(Color(.secondarySystemFill))
            }
            .strong { FontWeight(.semibold) }
            .link { ForegroundColor(ARPalette.tint) }
            .heading1 { configuration in
                configuration.label
                    .markdownMargin(top: 20, bottom: 12)
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.5)) }
            }
            .heading2 { configuration in
                configuration.label
                    .markdownMargin(top: 18, bottom: 10)
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.3)) }
            }
            .heading3 { configuration in
                configuration.label
                    .markdownMargin(top: 16, bottom: 8)
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.15)) }
            }
            .paragraph { configuration in
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.25))
                    .markdownMargin(top: 0, bottom: 12)
            }
            .listItem { configuration in
                configuration.label.markdownMargin(top: .em(0.25))
            }
            .blockquote { configuration in
                configuration.label
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Color(.separator).frame(width: 3)
                    }
                    .markdownTextStyle { ForegroundColor(.secondary) }
                    .markdownMargin(top: 0, bottom: 12)
            }
            .codeBlock { configuration in
                CodeBlockView(language: configuration.language, content: configuration.content)
                    .markdownMargin(top: 4, bottom: 12)
            }
            .tableCell { configuration in
                // Shared by chat replies and Paper pages: one element of at least 44 points.
                let cell = configuration.label
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                if selectableCells { cell } else { cell.textSelection(.disabled) }
            }
            .table { configuration in
                ScrollView(.horizontal, showsIndicators: false) {
                    configuration.label
                        .fixedSize(horizontal: true, vertical: true)
                        .markdownTableBorderStyle(.init(color: Color(.separator)))
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .markdownMargin(top: 0, bottom: 12)
            }
    }
}

struct CodeBlockView: View {
    let language: String?
    let content: String

    static let lineNumberThreshold = 6

    @State private var hasMore = false
    @ScaledMetric(relativeTo: .body) private var fadeWidth: CGFloat = 56

    private var code: String { content.trimmingCharacters(in: .newlines) }

    var body: some View {
        let lineCount = CodeBlockView.lineCount(code)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((language?.isEmpty == false ? language : nil) ?? "code")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .textSelection(.disabled)
                    // One element of at least 44 points, like a table cell: the audit read the word alone, 28 × 14 pt, as a
                    // target too small to hit, also when it was not selectable (verify-ui 51243019792).
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                Spacer()
                CopyButton(text: code, showsLabel: true)
            }
            .padding(.horizontal, 12)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    if lineCount >= CodeBlockView.lineNumberThreshold {
                        Text((1...lineCount).map(String.init).joined(separator: "\n"))
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text(highlighted)
                        .textSelection(.enabled)
                }
                .font(.system(.callout, design: .monospaced))
                // Ideal size: a run showed the gutter and code cut to 10 lines ("10…", "Counter()…") when the row was measured short.
                .fixedSize(horizontal: true, vertical: true)
                .padding(12)
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.width - geometry.contentOffset.x - geometry.containerSize.width > 1
            } action: { _, more in
                hasMore = more
            }
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    // Wide enough to fade a few characters, so a cut line reads as "scrolls" (audit #25: 28 pt faded one).
                    LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: fadeWidth)
                }
            }
        }
        .cardSurface()
    }

    static func lineCount(_ code: String) -> Int {
        code.isEmpty ? 1 : code.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    private var highlighted: AttributedString {
        var result = AttributedString()
        for token in SyntaxHighlighter.tokens(code, language: language) {
            var piece = AttributedString(token.text)
            switch token.kind {
            case .plain: break
            case .keyword: piece.foregroundColor = .pink
            case .string: piece.foregroundColor = .red
            case .comment: piece.foregroundColor = Color(.secondaryLabel)
            }
            result.append(piece)
        }
        return result
    }
}

struct CopyButton: View {
    let text: String
    var showsLabel = false
    var iconFont: Font = .footnote
    var symbol = "doc.on.doc"
    var tint: HierarchicalShapeStyle = .secondary

    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            Group {
                if showsLabel {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : symbol)
                        .labelStyle(.titleAndIcon)
                        .font(.footnote)
                } else {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : symbol)
                        .labelStyle(.iconOnly)
                        .font(iconFont)
                }
            }
            // The HIG minimum hit area, inside the label: a frame outside a borderless button grows the layout
            // but not the button, so the audit still found a symbol-sized hit area.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(tint)
        .sensoryFeedback(.impact(weight: .light), trigger: copied) { _, now in now }
        .accessibilityLabel("Copy")
    }
}

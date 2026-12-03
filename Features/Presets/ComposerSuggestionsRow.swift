import SwiftUI

/// What sits above the composer: on an empty chat, a short list of plain rows (a symbol and one line each, More last);
/// in a chat with messages or for a paste, one row of glass chips like the controls beside the field. What shows, and in
/// what order, is decided by `ComposerSuggestionLogic`.
struct ComposerSuggestionsRow: View {
    let suggestions: ComposerSuggestions
    let presets: PresetStore
    var onClipboard: (ClipboardKind) -> Void
    var onPreset: (PromptPreset) -> Void
    var onFollowUp: (String) -> Void
    var onDetected: () -> Void
    var onSend: (PromptPreset) -> Void
    var onEditPresets: () -> Void
    // One label height and one symbol box for every chip: symbols differ in height and glass sizes itself to its label,
    // so without these the pills come out at different heights. Scaled so they still follow Dynamic Type.
    @ScaledMetric(relativeTo: .subheadline) private var chipLabelHeight: CGFloat = 24
    @ScaledMetric(relativeTo: .subheadline) private var chipSymbolSide: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var listSymbolSide: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if suggestions.list { list } else { chipRow }
    }

    /// The empty chat's suggestions, stacked over the field like a short list. Plain rows, no glass: they read as text to
    /// tap, and the field and the mode switch below stay the only floating controls.
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(listItems) { item in
                switch item {
                case .preset(let preset): listRow(preset)
                case .more: moreMenu
                case .clipboard(let kind): clipboardChip(kind)
                case .followUp(let text): followUpChip(text)
                case .detected(let kind): detectedChip(kind)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("composer.suggestions")
    }

    /// At accessibility sizes each row wraps to several lines, so only the first row and More stay: the greeting above
    /// needs the room (it vanished at AccessibilityXL, verify-ui 47068392875). More still lists every preset.
    private var listItems: [ComposerSuggestion] {
        guard typeSize.isAccessibilitySize else { return suggestions.items }
        return Array(suggestions.items.prefix(1)) + suggestions.items.filter { $0 == .more }
    }

    /// One line: the title, then the detail in secondary text, so it reads as one phrase ("Learn Spanish a 7-day plan").
    private func listLabel(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: listSymbolSide, height: listSymbolSide)
            // Wraps instead of cutting: a truncated row failed the clipped-text audit (verify-ui 47068392875).
            Text("\(title)  \(Text(detail).foregroundStyle(.secondary))")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.body)
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }

    /// A starter's tap fills the composer and its context menu sends it at once; a row for the clipboard acts on the copy.
    private func listRow(_ preset: PromptPreset) -> some View {
        Button { onPreset(preset) } label: {
            listLabel(preset.title, detail: preset.cardDetail, symbol: preset.symbol)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .contextMenu {
            if suggestions.mode == .starters, preset.action == nil {
                Button("Send now", systemImage: "arrow.up.circle") { onSend(preset) }
                Button("Edit in composer", systemImage: "square.and.pencil") { onPreset(preset) }
            }
        }
        .accessibilityIdentifier("composer.suggestion.preset.\(preset.id)")
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // The chips' own glass container: the scroll view sits between them and the composer's.
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 8) {
                    ForEach(suggestions.items) { item in
                        switch item {
                        case .clipboard(let kind): clipboardChip(kind)
                        case .preset(let preset): presetChip(preset)
                        case .followUp(let text): followUpChip(text)
                        case .detected(let kind): detectedChip(kind)
                        case .more: moreMenu
                        }
                    }
                }
            }
        }
        // From the screen's leading edge, with the first chip on the page margin (the edge of the + button).
        .contentMargins(.leading, ARTheme.pagePadding, for: .scrollContent)
        .padding(.leading, -ARTheme.pagePadding)
        // The row's own edge effects drew a grey box the size of the row behind the cards (design review P1,
        // screenshots 46140428971 on iPad). Nothing floats over the row any more, so none is needed.
        .scrollEdgeEffectHidden(true, for: .all)
        // On the scroll view, not the HStack: an HStack would hand this id down to every chip.
        .accessibilityIdentifier("composer.suggestions")
    }

    /// What was copied, by kind, in the same glass as the presets. Tapping it puts the copy in the composer.
    private func clipboardChip(_ kind: ClipboardKind) -> some View {
        Button { onClipboard(kind) } label: {
            chipLabel(kind.title, kind.symbol)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .frame(minHeight: 44)
        .accessibilityHint("Puts it in the message to edit")
        .accessibilityIdentifier("composer.suggestion.clipboard")
    }

    /// Single line, one symbol box, one minimum height: the same size whatever the label or symbol.
    private func chipLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .frame(width: chipSymbolSide, height: chipSymbolSide)
            Text(title)
        }
        .font(.subheadline)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .truncationMode(.tail)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: chipLabelHeight)
    }

    private func followUpChip(_ text: String) -> some View {
        Button { onFollowUp(text) } label: {
            chipLabel(text, "text.bubble")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .frame(minHeight: 44)
        .accessibilityIdentifier("composer.suggestion.followup")
    }

    /// What the device found in the paste, in the same glass as the presets. Tapping it shows the details.
    private func detectedChip(_ kind: PasteKind) -> some View {
        Button { onDetected() } label: {
            chipLabel(PasteLogic.title(kind), ComposerSuggestionLogic.symbol(kind))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .frame(minHeight: 44)
        .accessibilityHint("Shows what was found in the paste")
        .accessibilityIdentifier("composer.suggestion.detected")
    }

    private func presetChip(_ preset: PromptPreset) -> some View {
        Button { onPreset(preset) } label: {
            chipLabel(preset.title, preset.symbol)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .frame(minHeight: 44)
        .accessibilityIdentifier("composer.suggestion.preset.\(preset.id)")
    }

    /// The phone use cases, then the presets (yours first, then the built-ins by category), and the way to edit them.
    private var moreMenu: some View {
        Menu {
            let all = presets.all
            let deviceItems = all.filter(\.onDevice)
            if !deviceItems.isEmpty { section("On this device", deviceItems) }
            let others = all.filter { !$0.onDevice }
            Section("Presets") {
                let mine = others.filter { presets.customIDs.contains($0.id) }
                if !mine.isEmpty { submenu("Yours", mine) }
                ForEach(PromptPreset.Category.allCases) { category in
                    let items = others.filter { $0.category == category && !presets.customIDs.contains($0.id) }
                    if !items.isEmpty { submenu(category.title, items) }
                }
            }
            Section {
                Button("Edit Presets…", systemImage: "slider.horizontal.3", action: onEditPresets)
                    .accessibilityIdentifier("composer.suggestion.edit")
            }
        } label: {
            // The last item, in the list's or the chips' own shape: a floating circle over the row hid a card's text and
            // failed the contrast audit (screenshots 46214512144).
            if suggestions.list {
                listLabel("More", detail: "all presets", symbol: "ellipsis")
            } else {
                chipLabel("More", "ellipsis")
            }
        }
        .menuStyle(.button)
        .modifier(MoreMenuStyle(isList: suggestions.list))
        .accessibilityLabel("More presets")
        .accessibilityIdentifier("composer.suggestion.more")
    }

    private func submenu(_ title: String, _ items: [PromptPreset]) -> some View {
        Menu(title) {
            ForEach(items) { preset in
                Button(preset.title, systemImage: preset.symbol) { onPreset(preset) }
            }
        }
    }

    private func section(_ title: String, _ items: [PromptPreset]) -> some View {
        Section(title) {
            ForEach(items) { preset in
                Button(preset.title, systemImage: preset.symbol) { onPreset(preset) }
            }
        }
    }
}

/// More is a plain row in the list and a glass capsule among the chips.
private struct MoreMenuStyle: ViewModifier {
    let isList: Bool

    func body(content: Content) -> some View {
        if isList {
            content.buttonStyle(.plain)
        } else {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
                .frame(minHeight: 44)
        }
    }
}

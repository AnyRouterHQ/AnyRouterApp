import SwiftUI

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
    private static let shadowRoom: CGFloat = 8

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

    /// The title over its detail, so each stays on one line of a phone. At accessibility sizes only the title: the symbol
    /// and the detail took the width and the height that the words of the title need.
    private func listLabel(_ title: String, detail: String? = nil, symbol: String) -> some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .frame(width: listSymbolSide, height: listSymbolSide)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                if let detail, !typeSize.isAccessibilitySize {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        // Your own preset has the first line of its prompt here, which can be long.
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .font(.body)
        .foregroundStyle(.primary)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        // Outside the frame: with little room a frame that has only a minimum gets shorter than its text, and the rows
        // were drawn over each other (screenshots 51193990784).
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(.rect)
    }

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
                // Room for the shadow of the glass, which the scroll view cut to a band behind the chips.
                .padding(.vertical, Self.shadowRoom)
            }
        }
        // To both edges of the page, so a chip leaves at the edge and not in front of an empty margin.
        .contentMargins(.horizontal, ARTheme.pagePadding, for: .scrollContent)
        .padding(.horizontal, -ARTheme.pagePadding)
        .padding(.vertical, -Self.shadowRoom)
        // The row's own edge effects drew a grey box the size of the row behind the cards (design review P1,
        // screenshots 46140428971 on iPad). Nothing floats over the row any more, so none is needed.
        .scrollEdgeEffectHidden(true, for: .all)
        // On the scroll view, not the HStack: an HStack would hand this id down to every chip.
        .accessibilityIdentifier("composer.suggestions")
    }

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
                listLabel("More presets", symbol: "ellipsis")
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

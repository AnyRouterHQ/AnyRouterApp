import SwiftUI

struct ModelTitle: View {
    var name: String?
    var title: String? = nil
    var tag: String? = nil
    var isLoading = false
    var brand: ModelBrand? = nil
    var identifier = "chat.model-title"
    var isLeading = false
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: isLeading ? .leading : .center, spacing: 0) {
            pill
            // Outside the button, so VoiceOver and the UI tests read it as its own text.
            if let tag {
                Text(tag).font(.caption2).foregroundStyle(.secondary).accessibilityIdentifier("chat.instructions-tag")
            }
        }
    }

    private var pill: some View {
        Button(action: action) {
            VStack(alignment: isLeading ? .leading : .center, spacing: 0) {
                if let title {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("chat.title")
                }
                HStack(spacing: 6) {
                    if let brand { PillLogo(brand: brand) }
                    nameText
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        // Plain text, no shape (operator): the chat list's hard top edge keeps reply text from reading through it.
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // VoiceOver reads label then value: "Model, <name>"; the chat's title is in the hint.
        .accessibilityLabel("Model")
        .accessibilityValue(AccessibilityLogic.modelPillValue(name: name, isLoading: isLoading))
        .accessibilityHint(title.map { "In \($0). Choose a model" } ?? "Choose a model")
        .accessibilityIdentifier(identifier)
    }

    private var nameText: some View {
        Text(name ?? (isLoading ? "Loading…" : "Choose model"))
            .font(title == nil ? .headline : .caption)
            // Primary under the title too: secondary failed the contrast audit on the bar (AccessibilityAuditTests
            // testChatWithAMessage, verify-ui 46175057758); the smaller size keeps the hierarchy.
            .foregroundStyle(.primary)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.8)
            .truncationMode(typeSize.isAccessibilitySize ? .tail : .middle)
            // The chevron hangs off the name's trailing edge without taking part in the layout, so the name is
            // aligned with the title above it (operator: the subtitle looked indented).
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ARPalette.quiet)
                    .fixedSize()
                    .alignmentGuide(.trailing) { $0[.leading] - 4 }
                    .accessibilityHidden(true)
            }
    }
}

private struct PillLogo: View {
    let brand: ModelBrand
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 20

    var body: some View { ModelLogo(brand: brand, size: size) }
}

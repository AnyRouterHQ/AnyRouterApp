import SwiftUI

struct ModelTitle: View {
    var name: String?
    var isLoading = false
    var brand: ModelBrand? = nil
    let identifier: String
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let brand { PillLogo(brand: brand) }
                nameText
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        // Plain text, no shape (operator).
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        // VoiceOver reads label then value: "Model, <name>".
        .accessibilityLabel("Model")
        .accessibilityValue(AccessibilityLogic.modelPillValue(name: name, isLoading: isLoading))
        .accessibilityHint("Choose a model")
        .accessibilityIdentifier(identifier)
    }

    private var nameText: some View {
        Text(name ?? (isLoading ? "Loading…" : "Choose model"))
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.8)
            .truncationMode(typeSize.isAccessibilitySize ? .tail : .middle)
            // The chevron hangs off the name's trailing edge without taking part in the layout, so the name stays centered.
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

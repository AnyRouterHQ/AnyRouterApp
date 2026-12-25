import SwiftUI

/// The one list row of the app, as in iOS Settings: an icon slot, a title, up to two lines of secondary text and
/// trailing accessories. The container adds the rest: a NavigationLink its chevron, a Toggle its switch, a Link or a
/// Button the tap. Plain content only: no glass and no card chrome on list rows.
struct ListRow<Icon: View, Accessory: View>: View {
    let title: String
    let secondary: Text?
    let icon: Icon
    let accessory: Accessory
    @Environment(\.dynamicTypeSize) private var typeSize

    init(
        _ title: String, subtitle: String? = nil,
        @ViewBuilder icon: () -> Icon, @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title, secondary: subtitle.flatMap { $0.isEmpty ? nil : Text($0) }, icon: icon, accessory: accessory)
    }

    init(
        _ title: String, secondary: Text?,
        @ViewBuilder icon: () -> Icon, @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.secondary = secondary
        self.icon = icon()
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 8) {
            if typeSize.isAccessibilitySize {
                // The label wraps the title around the icon at these sizes. The secondary text goes below both, in full:
                // inside the label it broke in odd places and was cut after two lines.
                VStack(alignment: .leading, spacing: 2) {
                    Label { Text(title) } icon: { icon }
                    secondaryText(lines: nil)
                }
            } else {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        // Two lines are a preview at the default size. Above it they cut off state such as "Downloading 42%".
                        secondaryText(lines: typeSize > .large ? nil : 2)
                    }
                    // Separators start under the title, not under the icon, as in iOS Settings.
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                } icon: {
                    icon
                }
            }
            Spacer(minLength: 0)
            accessory
        }
        // No height of its own: the list's row height already meets 44 pt, and a frame here stacked on the row padding
        // (Settings rows grew from 52 to 74 pt in screenshots 46014514092).
    }

    @ViewBuilder private func secondaryText(lines: Int?) -> some View {
        if let secondary {
            secondary.font(.subheadline).foregroundStyle(.secondary).lineLimit(lines)
        }
    }
}

extension ListRow where Accessory == EmptyView {
    init(_ title: String, subtitle: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.init(title, subtitle: subtitle, icon: icon) { EmptyView() }
    }

    init(_ title: String, secondary: Text?, @ViewBuilder icon: () -> Icon) {
        self.init(title, secondary: secondary, icon: icon) { EmptyView() }
    }
}

struct OutboundArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

#Preview {
    List {
        ListRow("On-Device Models", subtitle: "2 installed · 1.3 GB") {
            SettingsIcon(glyph: .symbol("cube"), color: .green)
        }
        ListRow("Read the full text", icon: { Image(systemName: "hand.raised") }) { OutboundArrow() }
    }
}

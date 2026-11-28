import SwiftUI

/// Temporary probe for the "Text clipped" audit finding on Label titles (UITests/LabelClipProbeTests.swift). With
/// `-ARDemoData YES -ARProbeLabelClip <variant>` the app shows only this screen: one row built the way the variant names,
/// in the list its screen uses, under a fixed-size Text of the same title that measures the title's natural height.
/// Removed with the fix.
struct LabelClipProbe: View {
    let variant: String
    @State private var selection: UUID?
    @ScaledMetric(relativeTo: .body) private var rowHeight = ARTheme.controlSize
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 22

    private static let drawerInsets = EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)

    private var title: String {
        if variant.hasPrefix("hub.") { return "Apple Intelligence" }
        if variant.hasPrefix("picker.") { return "Browse models" }
        return "Apps"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .fixedSize()
                    .padding()
                    .accessibilityIdentifier("probe.control")
                container
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder
    private var container: some View {
        if variant.hasPrefix("hub.") {
            // Settings › Local Models, the System section.
            List { Section("System") { hubRow } }
                .listStyle(.insetGrouped)
        } else if variant.hasPrefix("picker.") {
            // The model picker's Local tab, the Downloaded section.
            List { Section("Downloaded") { pickerRow } }
        } else if variant == "vstack.label" {
            VStack(alignment: .leading) {
                Label("Apps", systemImage: "square.grid.2x2")
                    .accessibilityIdentifier("probe.row")
                Spacer()
            }
            .padding()
        } else {
            // The drawer's list, as ThreadSidebar builds it.
            List(selection: $selection) { drawerRow }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 0)
        }
    }

    @ViewBuilder
    private var drawerRow: some View {
        switch variant {
        case "drawer.text":
            Text("Apps")
                .accessibilityIdentifier("probe.row")
        case "drawer.plain":
            Label("Apps", systemImage: "square.grid.2x2")
                .accessibilityIdentifier("probe.row")
        case "drawer.button":
            Button {} label: {
                Label("Apps", systemImage: "square.grid.2x2")
            }
            .accessibilityIdentifier("probe.row")
        case "drawer.no-fixedsize":
            Button {} label: {
                Label("Apps", systemImage: "square.grid.2x2")
                    .frame(minHeight: rowHeight)
            }
            .foregroundStyle(.primary)
            .listRowInsets(Self.drawerInsets)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("probe.row")
        case "drawer.no-minheight":
            Button {} label: {
                Label("Apps", systemImage: "square.grid.2x2")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.primary)
            .listRowInsets(Self.drawerInsets)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("probe.row")
        case "drawer.no-insets":
            Button {} label: {
                Label("Apps", systemImage: "square.grid.2x2")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: rowHeight)
            }
            .foregroundStyle(.primary)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("probe.row")
        default:
            // drawer.ours: ThreadSidebar.appsRow.
            Button {} label: {
                Label("Apps", systemImage: "square.grid.2x2")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: rowHeight)
            }
            .foregroundStyle(.primary)
            .listRowInsets(Self.drawerInsets)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("probe.row")
        }
    }

    private var appleLogo: ModelLogo {
        ModelLogo(brand: ModelBrand.resolve(id: "apple/foundation"), size: logoSize)
    }

    @ViewBuilder
    private var hubRow: some View {
        switch variant {
        case "hub.plain":
            Label("Apple Intelligence", systemImage: "cube")
                .accessibilityIdentifier("probe.row")
        case "hub.title-only":
            NavigationLink { Text("Detail") } label: {
                ListRow("Apple Intelligence") { appleLogo }
            }
            .accessibilityIdentifier("probe.row")
        case "hub.no-link":
            ListRow("Apple Intelligence", subtitle: "Available · Built in") { appleLogo }
                .accessibilityIdentifier("probe.row")
        case "hub.no-label":
            // ListRow's body with its Label taken out: the same icon, texts and spacing in a plain HStack.
            NavigationLink { Text("Detail") } label: {
                HStack(spacing: 8) {
                    appleLogo
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Intelligence")
                        Text("Available · Built in").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }
            .accessibilityIdentifier("probe.row")
        default:
            // hub.ours: LocalModelsScreen.systemSection's row.
            NavigationLink { Text("Detail") } label: {
                ListRow("Apple Intelligence", subtitle: "Available · Built in") { appleLogo }
            }
            .accessibilityIdentifier("probe.row")
        }
    }

    @ViewBuilder
    private var pickerRow: some View {
        if variant == "picker.plain" {
            Label("Browse models", systemImage: "square.stack.3d.up")
                .accessibilityIdentifier("probe.row")
        } else {
            // picker.ours: ModelPickerSheet's Browse models row.
            Button {} label: {
                Label("Browse models", systemImage: "square.stack.3d.up")
            }
            .accessibilityIdentifier("probe.row")
        }
    }
}

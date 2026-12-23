import SwiftData
import SwiftUI

/// The regular-width sidebar of the iPad split view. The iPhone lists chats in the Chats tab (`ChatListScreen`).
struct ThreadSidebar: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var rowHeight = ARTheme.controlSize
    @ScaledMetric(relativeTo: .body) private var scaledControlSize = ARTheme.controlSize
    /// The floating buttons stop growing at 60 pt: at the largest size they covered the last two rows.
    private var controlSize: CGFloat { min(scaledControlSize, 60) }
    @ScaledMetric(relativeTo: .title3) private var logoSize: CGFloat = 22
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]

    @State private var editing = ThreadEditing()
    @State private var summaries = ThreadSummaries()

    private var sections: ThreadListLogic.Sections {
        ThreadListLogic.sections(from: threads, includesBots: !AgentsEntry.isShown)
    }

    private var selection: Binding<UUID?> {
        Binding(
            get: { shell.selectedThreadID },
            set: { if let id = $0 { shell.select(threadID: id, closeSidebar: false) } }
        )
    }

    var body: some View {
        List(selection: selection) {
            if AgentsEntry.isShown { AgentsEntry(minHeight: rowHeight).rowInsets() }
            appsRow
            artifactsRow
            if sections.isEmpty {
                Text("No chats yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
            if !sections.pinned.isEmpty {
                header("Pinned")
                rows(sections.pinned)
            }
            if !sections.recent.isEmpty {
                header("Recents") {
                    Button { shell.presentSearch() } label: {
                        HStack(spacing: 4) { Text("View all"); Image(systemName: "chevron.right").imageScale(.small) }
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .accessibilityIdentifier("sidebar.viewall")
                }
                rows(sections.recent)
            }
        }
        .listStyle(.plain)
        // Rows set their own 44 pt; the section titles stay as short as their text.
        .environment(\.defaultMinListRowHeight, 0)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        // A bar, not an inset, so the rows get the scroll edge effect under the header.
        .safeAreaBar(edge: .top, spacing: 8) { titleRow }
        // Hand-made, in a bar: as system bottom-bar items the toolbar drew a bare "+" for New chat (screenshots
        // 46140428971, 46145329030), and the operator keeps the gear and the "New chat" capsule.
        .safeAreaBar(edge: .bottom, spacing: 0) { bottomBar }
        .threadEditingDialogs($editing)
    }

    fileprivate static let margin: CGFloat = 16

    private var titleRow: some View {
        HStack(spacing: 8) {
            if !typeSize.isAccessibilitySize {
                ARLogoMark(size: logoSize).foregroundStyle(.primary).accessibilityHidden(true)
            }
            Text("AnyRouter")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sidebar.header")
            Spacer()
            Button { shell.presentSearch() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityLabel("Search chats")
            .accessibilityIdentifier("sidebar.search")
        }
        .frame(minHeight: 44)
        .padding(.horizontal, Self.margin)
        // Like the system's bars, which stop growing: at the largest size the name broke into "Any-Rout-er".
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Section titles are rows, not `Section` headers: a plain list puts about 22 pt above each header that SwiftUI
    /// cannot remove, and makes them sticky. 20 pt above, 6 pt below, the system header style.
    private func header<Trailing: View>(
        _ title: LocalizedStringKey, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                // Bold, not semibold: secondary text at this size "nearly passed" contrast in dark mode (accessibility
                // audit, drawer, verify-ui 46150715558); bold text of this size counts as large text. Still the
                // operator's secondary section title.
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            // Both do not fit on one line of the column at accessibility sizes.
            if typeSize.isAccessibilitySize { trailing().font(.subheadline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // An overlay centred on the title, same font, so its text sits on the title's baseline while its 44 pt target
        // reaches into the gaps above and below without making the title row taller. A negative padding kept the row
        // short but shrank the target itself to about 20 pt (accessibility audit: View all hit area).
        .overlay(alignment: .trailing) { if !typeSize.isAccessibilitySize { trailing().font(.subheadline) } }
        .listRowInsets(EdgeInsets(top: 20, leading: Self.margin, bottom: 6, trailing: Self.margin))
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private var bottomBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack {
                Button { shell.presentSettings(closeSidebar: false) } label: {
                    Image(systemName: "gearshape")
                        .font(.body.weight(.medium))
                        .frame(width: controlSize, height: controlSize)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .contentShape(.circle)
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("sidebar.settings")
                Spacer()
                Button { shell.newChat(closeSidebar: false) } label: { newChatLabel }
                .accessibilityIdentifier("sidebar.compose")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
        }
        .padding(.horizontal, Self.margin)
        .padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var newChatLabel: some View {
        if typeSize.isAccessibilitySize {
            // Icon only at accessibility sizes: the gear plus a text capsule is wider than the drawer there.
            // The Label keeps "New chat" as the accessibility label.
            Label("New chat", systemImage: "square.and.pencil")
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .frame(width: controlSize, height: controlSize)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        } else {
            Label("New chat", systemImage: "square.and.pencil")
                .font(.body.weight(.medium))
                // Never cut: at large text the capsule grows instead (the audit flagged "New chat" clipped).
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: controlSize)
                .glassEffect(.regular.interactive(), in: .capsule)
                .contentShape(.capsule)
        }
    }

    private var appsRow: some View {
        Button { shell.open(.apps, closeSidebar: false) } label: {
            areaLabel("Apps", symbol: "square.grid.2x2")
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: rowHeight)
        }
        .foregroundStyle(.primary)
        .rowInsets()
        .accessibilityIdentifier("sidebar-apps")
    }

    private var artifactsRow: some View {
        Button { shell.open(.artifacts, closeSidebar: false) } label: {
            areaLabel("Artifacts", symbol: "square.stack.3d.up")
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: rowHeight)
        }
        .foregroundStyle(.primary)
        .rowInsets()
        .accessibilityIdentifier("sidebar-artifacts")
    }

    /// Words only at accessibility sizes: next to its symbol "Artifacts" broke in the middle.
    @ViewBuilder private func areaLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        if typeSize.isAccessibilitySize { Text(title) } else { Label(title, systemImage: symbol) }
    }

    private func rows(_ items: [ThreadRecord]) -> some View {
        ForEach(items) { thread in
            ThreadRow(thread: thread, now: .now, summaries: summaries)
                .padding(.vertical, 8)
                .frame(minHeight: rowHeight)
                .rowInsets()
                .tag(thread.id)
                .threadActions(thread, editing: $editing)
        }
    }
}

private extension View {
    func rowInsets() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: ThreadSidebar.margin, bottom: 0, trailing: ThreadSidebar.margin))
            .listRowSeparator(.hidden)
    }
}

#Preview("Sidebar") {
    let container = try! ModelContainer.anyRouter(inMemory: true)
    for (i, title) in ["Trip to Lisbon", "Swift concurrency", "Recipe ideas"].enumerated() {
        let t = ThreadRecord(title: title, isPinned: i == 0)
        container.mainContext.insert(t)
    }
    return ThreadSidebar()
        .environment(ShellModel())
        .modelContainer(container)
}

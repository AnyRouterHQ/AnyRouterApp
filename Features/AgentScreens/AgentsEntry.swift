import SwiftUI

/// The way into Bots in the iPad sidebar, above Apps. On iPhone Bots is a tab.
struct AgentsEntry: View {
    /// Everything of agents that a user or iOS can reach asks `isShown`: this row, the tab, wake-ups, background time, notifications
    /// and the Run Bot action. It goes with `RunAgentIntent.isDiscoverable`, which has to be a literal. Off, only demo data
    /// and the UI tests see the row.
    static let isReleased = true
    static var isShown: Bool { isReleased || DemoData.isEnabled }

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var failure: String?

    var body: some View {
        let waiting = app.agents.waitingCountWithChannels
        Button { shell.pick(.area(.bots)) } label: {
            // Words only at accessibility sizes, as the other areas of the sidebar.
            if typeSize.isAccessibilitySize { Text("Bots") } else { Label("Bots", systemImage: RootTab.bots.systemImage) }
        }
        .foregroundStyle(.primary)
        .badge(waiting)
        .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for you")
        .accessibilityIdentifier("sidebar-agents")
        .contextMenu { quickList }
        .accessibilityActions { quickList }
        .failureAlert($failure)
    }

    private var quickList: some View {
        BotQuickListButtons(
            entries: app.agents.quickList,
            open: { shell.openChat(of: $0, in: app, failure: $failure) },
            create: { shell.requestNewBot() })
    }
}

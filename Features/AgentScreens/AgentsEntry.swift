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
    var minHeight: CGFloat = 44

    var body: some View {
        let waiting = app.agents.waitingCountWithChannels
        Button { shell.open(.agents, closeSidebar: false) } label: {
            Label("Bots", systemImage: AgentFormLogic.defaultSymbol)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: minHeight)
        }
        .foregroundStyle(.primary)
        .badge(waiting)
        .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for you")
        .accessibilityIdentifier("sidebar-agents")
    }
}

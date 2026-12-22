import SwiftUI

/// The way into Agents: first in the Apps tab on iPhone, above Apps in the iPad sidebar. Both places draw this row, so
/// moving Agents to a tab of its own means a `RootTab` with `AgentsSheet(showsClose: false)` and no row.
struct AgentsEntry: View {
    /// Everything of agents that a user or iOS can reach asks `isShown`: this row, wake-ups, background time, notifications
    /// and the Run Agent action. Turn this on together with `RunAgentIntent.isDiscoverable`, which has to be a literal. Until
    /// then only demo data and the UI tests see the row.
    static let isReleased = false
    static var isShown: Bool { isReleased || DemoData.isEnabled }

    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    var minHeight: CGFloat = 44

    var body: some View {
        let waiting = app.agents.waitingCount
        Button { shell.open(.agents, closeSidebar: false) } label: {
            Label("Agents", systemImage: AgentFormLogic.defaultSymbol)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: minHeight)
        }
        .foregroundStyle(.primary)
        .badge(waiting)
        .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for you")
        .accessibilityIdentifier("sidebar-agents")
    }
}

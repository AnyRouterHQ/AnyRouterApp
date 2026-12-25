import SwiftUI

/// A bot's face at rest, for rows that only name the bot. Without the bot's id, a bot that has no face yet shows its symbol.
struct AgentIcon: View {
    private let icon: String?
    private let id: String?
    private let size: CGFloat
    @ScaledMetric private var symbolSize: CGFloat

    init(_ icon: String?, id: String? = nil, size: CGFloat = 28) {
        self.icon = icon
        self.id = id
        self.size = size
        _symbolSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    private var avatar: BotAvatar? {
        if let id { return BotAvatar(icon: icon, id: id) }
        guard let icon, BotAvatar.isCode(icon) else { return nil }
        return BotAvatar(icon: icon, id: "")
    }

    /// A name this iOS version does not have (typed on another device) shows the default one.
    private var symbol: String {
        guard let icon, icon != AgentFormLogic.defaultSymbol, UIImage(systemName: icon) != nil else { return RootTab.bots.systemImage }
        return icon
    }

    var body: some View {
        if let avatar {
            BotAvatarView(avatar, size: size).accessibilityHidden(true)
        } else {
            Image(systemName: symbol).resizable().scaledToFit().frame(width: symbolSize, height: symbolSize)
        }
    }
}

struct AgentRunRow: View {
    let run: AgentInstanceRun

    var body: some View {
        let state = AgentRunTextLogic.rowState(of: run)
        ListRow(title(state), subtitle: details) {
            Image(systemName: state.symbol).foregroundStyle(run.status == .failed ? Color.red : Color.secondary)
        }
    }

    private func title(_ state: AgentRunTextLogic.State) -> String {
        guard run.status == .failed else { return state.title }
        return "\(state.title): \(AgentRunTextLogic.shortReason(run.failure ?? .other))"
    }

    private var details: String {
        [run.startedAt.formatted(.relative(presentation: .named)), AgentRunTextLogic.trigger(run.trigger)].joined(separator: " · ")
    }
}

extension View {
    /// Why an action did not work, in the store's own words.
    func failureAlert(_ message: Binding<String?>) -> some View {
        alert(
            "That Didn't Work",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }

    /// Asks before the agent with this id is deleted.
    func agentDeletion(_ id: Binding<String?>, onDelete: @escaping (String) -> Void) -> some View {
        modifier(AgentDeletion(id: id, onDelete: onDelete))
    }
}

private struct AgentDeletion: ViewModifier {
    @Environment(AppState.self) private var app
    @Binding var id: String?
    let onDelete: (String) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete this bot?", isPresented: Binding(get: { id != nil }, set: { if !$0 { id = nil } }),
            titleVisibility: .visible, presenting: id
        ) { id in
            Button("Delete Bot", role: .destructive) { onDelete(id) }
                .accessibilityIdentifier("agent.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(AgentFormLogic.deleteNote(isSaved: app.agents.hasServerCopy(id)))
        }
    }
}

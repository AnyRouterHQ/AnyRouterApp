import SwiftUI

/// An agent's symbol. A name this iOS version does not have (typed on another device) shows the default one.
struct AgentIcon: View {
    let symbol: String?
    @ScaledMetric private var size: CGFloat

    init(_ symbol: String?, size: CGFloat = 22) {
        self.symbol = symbol
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    private var name: String {
        guard let symbol, UIImage(systemName: symbol) != nil else { return AgentFormLogic.defaultSymbol }
        return symbol
    }

    var body: some View {
        Image(systemName: name).resizable().scaledToFit().frame(width: size, height: size)
    }
}

struct AgentRunRow: View {
    let run: AgentInstanceRun

    var body: some View {
        let state = AgentRunTextLogic.state(run.status)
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
            "Delete this agent?", isPresented: Binding(get: { id != nil }, set: { if !$0 { id = nil } }),
            titleVisibility: .visible, presenting: id
        ) { id in
            Button("Delete Agent", role: .destructive) { onDelete(id) }
                .accessibilityIdentifier("agent.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(AgentFormLogic.deleteNote(isSaved: app.agents.hasServerCopy(id)))
        }
    }
}

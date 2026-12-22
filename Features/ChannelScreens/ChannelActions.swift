import SwiftUI

/// What can be done with a channel, for the menu of its row, the menu of its page and VoiceOver. It takes what it needs as
/// values, as `AgentActions` does.
struct ChannelActions: View {
    let app: AppState
    let shell: ShellModel
    let channel: ChannelRecord
    /// The page of the channel has no need to open it.
    var opens = true
    let onEdit: (ChannelRecord) -> Void
    @Binding var deletingID: String?
    @Binding var failure: String?

    var body: some View {
        let isPaused = channel.status == .paused
        if opens {
            Button("Open Channel", systemImage: ChannelFormLogic.symbol) { shell.agentPath.append(.channel(channel.id)) }
        }
        if app.agents.nextRequest(in: channel.id) != nil {
            Button("Stop", systemImage: "stop.circle") { app.channelRunner?.stop(channel.id) }
                .accessibilityIdentifier("channel.stop")
        }
        Button("Edit", systemImage: "pencil") { onEdit(channel) }
            .accessibilityIdentifier("channel.edit")
        if let thread = app.agents.channelThread(channel.id), !thread.messages.isEmpty {
            ShareLink(item: ThreadShareItem(thread) { app.agents.author(of: $0) }, preview: SharePreview(channel.name)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("channel.share")
        }
        // A channel without a lead cannot go on. Its chat asks for one.
        if !isPaused || channel.setup.members[channel.leadID] != nil {
            Button(isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.circle" : "pause.circle") {
                do { try isPaused ? app.resumeChannel(channel.id) : app.pauseChannel(channel.id) } catch {
                    failure = error.localizedDescription
                }
            }
            .accessibilityIdentifier(isPaused ? "channel.resume" : "channel.pause")
        }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { deletingID = channel.id }
                .accessibilityIdentifier("channel.delete")
        }
    }
}

extension View {
    /// Asks before the channel with this id is deleted.
    func channelDeletion(_ id: Binding<String?>, failure: Binding<String?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(ChannelDeletion(id: id, failure: failure, onDelete: onDelete))
    }
}

private struct ChannelDeletion: ViewModifier {
    @Environment(AppState.self) private var app
    @Binding var id: String?
    @Binding var failure: String?
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete this channel?", isPresented: Binding(get: { id != nil }, set: { if !$0 { id = nil } }),
            titleVisibility: .visible, presenting: id
        ) { id in
            Button("Delete Channel", role: .destructive) { delete(id) }
                .accessibilityIdentifier("channel.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its messages and the work behind them are deleted from this device. The bots stay.")
        }
    }

    private func delete(_ id: String) {
        // The work ends first, so nothing is written to a channel that is going away.
        app.channelRunner?.stop(id)
        do {
            try app.agents.deleteChannel(id)
            onDelete()
        } catch {
            failure = error.localizedDescription
        }
    }
}

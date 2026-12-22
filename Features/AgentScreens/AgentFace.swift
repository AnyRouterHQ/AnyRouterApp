import SwiftUI

/// The face of a bot, as it is right now.
struct AgentFace: View {
    let agent: AgentInstanceRecord
    var size: CGFloat
    /// Off for all but a few faces of a list, so it stays calm.
    var isStill = false

    @Environment(AppState.self) private var app
    @State private var reply: BotMood?
    @State private var finished = 0
    @State private var isJustDone = false

    var body: some View {
        let status = app.agents.status(of: agent)
        let isWorking = reply != nil || status == .running
        BotAvatarView(
            app.agents.avatar(of: agent), mood: AgentListLogic.mood(status, reply: reply, isJustDone: isJustDone), size: size,
            isStill: isStill)
            // Looked at once a second and only during a reply: the text of a reply changes many times a second, and a face
            // that followed each change would draw its whole list again.
            .task(id: LiveReplies.shared.ids) {
                repeat {
                    let mood = app.agents.liveMood(of: agent.id)
                    if mood != reply { reply = mood }
                    guard mood != nil else { return }
                    try? await Task.sleep(for: .seconds(1))
                } while !Task.isCancelled
            }
            .onChange(of: isWorking) { was, isWorking in
                if was, !isWorking { finished += 1 }
            }
            .task(id: finished) {
                isJustDone = finished > 0
                try? await Task.sleep(for: .seconds(3))
                (isJustDone, finished) = (false, 0)
            }
    }
}

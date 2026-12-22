import SwiftUI

/// The head of a bot's chat: its face, its name and a small mark for where its model runs. A tap opens the bot's page. The
/// model itself is picked in the More menu. The chat of a channel has the same head with a few faces.
struct BotChatHeader<Face: View>: View {
    let name: String
    /// What VoiceOver says in place of the face: "Working now", "Paused…".
    let state: String
    /// Nil while the chat has no model.
    let place: ChatHeaderLogic.ModelPlace?
    var isChannel = false
    let action: () -> Void
    @ViewBuilder let face: Face

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                face
                Text(name).font(.headline).lineLimit(1)
                if let place {
                    Image(systemName: place.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(place.text)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityValue(state)
        .accessibilityHint(isChannel ? "Opens the page of this channel" : "Opens the page of this bot")
        .accessibilityIdentifier(isChannel ? "chat.channel" : "chat.bot")
    }
}

#Preview("Bot header") {
    VStack(alignment: .leading, spacing: 16) {
        BotChatHeader(name: "Morning news", state: "Working now", place: .device, action: {}) { AgentIcon("newspaper", size: 32) }
        BotChatHeader(name: "Price watch", state: "Runs when you ask", place: .cloud, action: {}) { AgentIcon("tag", size: 32) }
    }
    .padding()
}

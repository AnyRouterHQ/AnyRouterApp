import SwiftUI

/// The head of a chat: whose it is, and what goes on there. The label of the menu with everything about the chat; the head of
/// a channel opens its page.
struct ChatHeaderLabel<Face: View>: View {
    let name: String
    let line: String?
    /// The small mark of where a bot's model runs. Nil leaves it out.
    var place: ChatHeaderLogic.ModelPlace?
    var symbol = "chevron.down"
    @ViewBuilder let face: Face

    var body: some View {
        HStack(spacing: 8) {
            face.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(name).font(.headline).lineLimit(1)
                    Image(systemName: symbol).font(.caption2.weight(.semibold)).foregroundStyle(ARPalette.quiet)
                }
                if let line {
                    HStack(spacing: 4) {
                        if let place { Image(systemName: place.symbol).imageScale(.small) }
                        Text(line).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(ARPalette.quiet)
                }
            }
        }
        .foregroundStyle(.primary)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

extension View {
    /// Puts the head of a chat at the start of the space between the buttons of its bar. The bar gives this slot its ideal
    /// width, in the middle and right against the buttons, so the head asks for more than there is and keeps its own distance.
    func leadingInBar() -> some View {
        padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(idealWidth: 2000, maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Chat header") {
    VStack(alignment: .leading, spacing: 16) {
        ChatHeaderLabel(name: "Everything", line: "2 bots need you") { EverythingFace(size: 36) }
        ChatHeaderLabel(name: "Morning news", line: "Working now", place: .device) { AgentIcon("newspaper", size: 36) }
    }
    .padding()
}

import CoreGraphics
import Foundation

/// What the chat's top bar shows above the model name.
enum ChatHeaderLogic {
    /// The chat's title once it has a reply; before that the title is only the first message's words or "New chat".
    /// Nil leaves the model name alone in the bar.
    static func title(_ threadTitle: String?, hasReply: Bool) -> String? {
        guard hasReply, let title = threadTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }

    /// Width of the leading title. A long title used to draw through the More button
    /// (TestFlight note "Title is overflow", iPhone 17 Pro).
    /// 190 leaves the menu and the trailing group; New chat is its own 44 pt button on top of that.
    static let trailingReserve: CGFloat = 190
    static let newChatExtra: CGFloat = 70
    static let minimumWidth: CGFloat = 80

    static func titleWidth(screen: CGFloat, showsNewChat: Bool) -> CGFloat {
        let reserve = trailingReserve + (showsNewChat ? newChatExtra : 0)
        return max(minimumWidth, screen - reserve)
    }
}

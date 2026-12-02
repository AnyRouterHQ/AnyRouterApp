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

    /// Space kept between the title and the next toolbar control. The control sizes themselves
    /// come from the bar, so a long title fills whatever is left on that screen.
    static let titleSpacing: CGFloat = 8

    /// Width from the title's leading edge to the nearest trailing control, minus `titleSpacing`.
    /// Nil until both edges have been measured.
    static func availableWidth(titleMinX: CGFloat?, trailingMinX: CGFloat?) -> CGFloat? {
        guard let titleMinX, let trailingMinX else { return nil }
        let width = trailingMinX - titleMinX - titleSpacing
        guard width > 0 else { return nil }
        return width
    }

    /// The nearer trailing control. New chat sits to the left of More when both are showing.
    static func trailingEdge(newChatMinX: CGFloat?, moreMinX: CGFloat?) -> CGFloat? {
        switch (newChatMinX, moreMinX) {
        case let (newChat?, more?): min(newChat, more)
        case let (newChat?, nil): newChat
        case let (nil, more?): more
        case (nil, nil): nil
        }
    }
}

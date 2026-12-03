import SwiftUI

/// "At the bottom" is whether the list's end marker is on screen (`onScrollVisibilityChange`), not offset arithmetic.
/// The arithmetic (offset plus container against content plus the bottom inset) is the only input that could keep the
/// jump button up at rest at the bottom, and it did: with the composer, its chips and the keyboard under the list, its
/// idea of the bottom and the real one differ, so the button stayed and following never came back.
enum ScrollFollow {
    static func following(from old: ScrollPhase, to new: ScrollPhase, atBottom: Bool, was following: Bool) -> Bool {
        switch new {
        case .tracking, .interacting:
            return false
        case .idle:
            return old == .decelerating || old == .interacting || old == .tracking ? atBottom : following
        default:
            return following
        }
    }

    static func showsJumpButton(following: Bool, atBottom: Bool) -> Bool { !following && !atBottom }

    enum Event: Equatable {
        case messagesChanged(isStreaming: Bool, lastIsQuestion: Bool)
        case streamStarted
        case streamEnded
    }

    enum Settle: Equatable {
        case question(UUID)
        case bottom
        case stay
    }

    static func settle(after event: Event, lastQuestionID: UUID?) -> Settle {
        switch event {
        case .streamEnded:
            return .stay
        case .streamStarted:
            return lastQuestionID.map(Settle.question) ?? .bottom
        case .messagesChanged(let isStreaming, let lastIsQuestion):
            // A send adds the question before the stream starts: settle on it once, not on the end first.
            guard isStreaming || lastIsQuestion, let lastQuestionID else { return .bottom }
            return .question(lastQuestionID)
        }
    }

    /// The height the last row's minimum is measured against: the list's height without the keyboard. The keyboard only
    /// takes height away, so at one width the tallest container seen is the keyboard-free one; a new width (a rotation, a
    /// resized window) starts over. Measured with the keyboard up, the row was too short once it went down: the scroll
    /// view clamped the offset to the shorter content before the row grew, and no later scroll moved it (verify-ui
    /// 46196494107).
    static func keyboardFreeHeight(current: CGFloat, old: CGSize, new: CGSize) -> CGFloat {
        old.width == new.width && current > 0 ? max(current, new.height) : new.height
    }

    static func lastRowMinHeight(visible: CGFloat, question: CGFloat?, spacing: CGFloat, trailing: CGFloat) -> CGFloat {
        guard let question else { return max(0, visible - trailing) }
        return max(0, visible - question - spacing - trailing)
    }
}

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

    /// `lastWordsShown`: the end of the newest message is on screen. A short last turn is filled up to one view (D27), and
    /// below its words there is only that empty room, which is nothing to jump to (TestFlight #120).
    static func showsJumpButton(following: Bool, atBottom: Bool, lastWordsShown: Bool) -> Bool {
        !following && !atBottom && !lastWordsShown
    }

    /// The jump to the end moves there when the end is near, and is there at once when it is far: a long ride past text
    /// nobody can read says nothing.
    static func animatesJump(toEnd distance: CGFloat, visible: CGFloat, reduceMotion: Bool) -> Bool {
        !reduceMotion && distance <= visible * 2
    }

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

    /// The height the last row's minimum is measured against: the list's height without the keyboard. The keyboard takes
    /// height away only while the message field has the focus, so then the tallest container seen is the keyboard-free
    /// one; a new width (a rotation, a resized window) starts over. Measured with the keyboard up, the row was too short
    /// once it went down: the scroll view clamped the offset to the shorter content before the row grew, and no later
    /// scroll moved it (verify-ui 46196494107).
    /// Without the focus a shorter container is the real one: the first layout of an opened chat comes before the
    /// composer and its chips are measured. Keeping that taller height made the last row too long, so a short chat opened
    /// with its messages above the screen (screenshots 51022719615).
    static func keyboardFreeHeight(current: CGFloat, old: CGSize, new: CGSize, isTyping: Bool) -> CGFloat {
        guard old.width == new.width, current > 0 else { return new.height }
        // The keyboard going down after a send only gives height back, so growth keeps the tallest height.
        return !isTyping && new.height < old.height ? new.height : max(current, new.height)
    }

    static func lastRowMinHeight(visible: CGFloat, question: CGFloat?, spacing: CGFloat, trailing: CGFloat) -> CGFloat {
        guard let question else { return max(0, visible - trailing) }
        return max(0, visible - question - spacing - trailing)
    }
}

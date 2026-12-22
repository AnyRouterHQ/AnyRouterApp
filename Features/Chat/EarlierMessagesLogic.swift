import SwiftUI

/// Which messages of a chat are laid out. The list lays out every row it holds (D32), so a long chat opens with its
/// newest messages and older ones come a page at a time when the reader reaches the top.
enum EarlierMessages {
    static let page = 30

    /// The index of the oldest message to lay out: `first`, or the newest page when there is no such message.
    static func start(from first: UUID?, in ids: [UUID]) -> Int {
        first.flatMap { ids.firstIndex(of: $0) } ?? pageBefore(ids.count)
    }

    static func pageBefore(_ start: Int) -> Int { max(0, start - page) }

    /// Older messages come without a tap once the reader has scrolled to the top and the list rests. Not during the
    /// scroll, because the list cannot be held in place then, and not while the list follows its end, as when a chat opens.
    static func loadsByItself(buttonVisible: Bool, phase: ScrollPhase, following: Bool) -> Bool {
        buttonVisible && phase == .idle && !following
    }
}

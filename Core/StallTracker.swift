import Foundation
import os

struct MainThreadStall: Equatable, Sendable {
    var date: Date
    var duration: TimeInterval
    /// What the app said it was doing (see `MainThreadWatchdog.mark`). Fixed words only, never user text.
    var context: String
}

struct StallTracker: Equatable {
    var threshold: TimeInterval
    private var stalledSince: TimeInterval?

    init(threshold: TimeInterval) {
        self.threshold = threshold
    }

    var isStalled: Bool { stalledSince != nil }

    /// The last time the main thread was known to be responsive. A sleeping run loop is responsive right now;
    /// a busy one has been working since it last woke up.
    static func lastBeat(mainIsIdle: Bool, busySince: TimeInterval, now: TimeInterval) -> TimeInterval {
        mainIsIdle ? now : busySince
    }

    mutating func observe(now: TimeInterval, lastBeat: TimeInterval) -> TimeInterval? {
        if let since = stalledSince {
            guard lastBeat > since else { return nil }
            stalledSince = nil
            return lastBeat - since
        }
        if now - lastBeat >= threshold { stalledSince = lastBeat }
        return nil
    }
}

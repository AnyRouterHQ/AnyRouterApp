import Foundation

/// The keep-or-drop rule of agent v2 U15: "Keep reuse only if median time to first token drops by more than twice the
/// spread." Pure, so the rule is tested without a device. A person reads the verdict and acts on it; no test fails on it.
enum AppleSessionABRule {
    /// One turn of the chat, over the runs of both arms. Times are milliseconds to the first token.
    struct TurnResult: Equatable {
        var turn: Int
        var reusedMedian: Double
        var freshMedian: Double
        /// The larger of the two arms' ranges (largest run minus smallest). Strict on purpose: five runs say little.
        var spread: Double

        /// How much sooner the first token came with reuse. Negative when reuse was slower.
        var drop: Double { freshMedian - reusedMedian }
        var passes: Bool { drop > 2 * spread }
    }

    enum Verdict: String, Equatable {
        case keep, drop
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    static func range(_ values: [Double]) -> Double {
        (values.max() ?? 0) - (values.min() ?? 0)
    }

    static func result(turn: Int, reused: [Double], fresh: [Double]) -> TurnResult {
        TurnResult(
            turn: turn, reusedMedian: median(reused), freshMedian: median(fresh), spread: max(range(reused), range(fresh)))
    }

    /// Keep only when every turn passes. A gain on turn 2 alone, or a loss on turn 3, is not the gain the session is for.
    static func verdict(_ results: [TurnResult]) -> Verdict {
        !results.isEmpty && results.allSatisfy(\.passes) ? .keep : .drop
    }

    static func summary(_ results: [TurnResult], verdict: Verdict) -> String {
        let turns = results.map {
            "turn \($0.turn): reused \(Int($0.reusedMedian)) ms, fresh \(Int($0.freshMedian)) ms, drop \(Int($0.drop)) ms, spread \(Int($0.spread)) ms, \($0.passes ? "passes" : "fails")"
        }
        return turns.joined(separator: "; ") + ". Verdict: \(verdict.rawValue)."
    }
}

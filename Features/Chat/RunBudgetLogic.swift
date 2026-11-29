import Foundation

/// Room for tool results inside one run on a small window (agent design 3.4): each new result is cut to what the window
/// has left, and when the next round would not fit, results older than the newest three become one-line stubs that keep
/// the address, so the model can fetch it again. Error results are cleared last: they tell the model what not to try
/// again (agent v2 U20). A cloud run only clears, in large steps.
enum RunBudgetLogic {
    /// The fewest tokens one cloud clearing frees: each clearing breaks the provider's prompt cache from that point.
    static let cloudClearingStep = 8_000

    /// One tool answer as the run keeps it.
    struct Result: Equatable, Sendable {
        let name: String
        let argumentsJSON: String
        let text: String
        var isError = false
    }

    /// Results never cleared: the newest few are what the model is working with.
    static let keptResults = 3

    /// One new result may take the smaller of a fixed cap and a third of what is left.
    static func resultCap(window: Int, left: Int) -> Int {
        min(window > 4096 ? 800 : 400, max(left, 0) / 3)
    }

    /// `text` cut to at most `tokens` tokens by the honest counter, with a note when it was cut.
    static func clip(_ text: String, tokens: Int) -> String {
        guard TokenCountLogic.estimate(text) > tokens else { return text }
        let note = "\n[Cut to fit the model's window.]"
        var low = 0
        var high = text.count
        while low < high {
            let middle = (low + high + 1) / 2
            if TokenCountLogic.estimate(String(text.prefix(middle)) + note) <= tokens { low = middle } else { high = middle - 1 }
        }
        return String(text.prefix(low)) + note
    }

    private static let stubStart = "[Result cleared: "

    /// The line that stands for a cleared result: what was called, on what, and how long the answer was.
    static func stub(_ result: Result) -> String {
        let arguments = JSONValue.parse(result.argumentsJSON)
        let target = arguments?["url"]?.string ?? arguments?["query"]?.string
        return stubStart + "\(result.name)\(target.map { " " + $0 } ?? ""), \(result.text.count) characters]"
    }

    /// Whether a result's text is the stub of a cleared one.
    static func isStub(_ text: String) -> Bool { text.hasPrefix(stubStart) }

    /// The results in the order they are cleared: the oldest first and error results after the rest, never one of the
    /// newest `keptResults`.
    private static func clearingOrder(_ rounds: [[Result]]) -> [(round: Int, index: Int)] {
        let positions = rounds.indices.flatMap { round in rounds[round].indices.map { (round: round, index: $0) } }.dropLast(keptResults)
        let isError = { (position: (round: Int, index: Int)) in rounds[position.round][position.index].isError }
        return positions.filter { !isError($0) } + positions.filter(isError)
    }

    private static func stubbed(_ result: Result) -> Result {
        Result(name: result.name, argumentsJSON: result.argumentsJSON, text: stub(result), isError: result.isError)
    }

    /// The rounds with the first `count` results in clearing order stubbed.
    static func stubbing(_ rounds: [[Result]], oldest count: Int) -> [[Result]] {
        var rounds = rounds
        for (round, index) in clearingOrder(rounds).prefix(count) {
            rounds[round][index] = stubbed(rounds[round][index])
        }
        return rounds
    }

    /// How many of the oldest results a cloud run stubs, when `sent` were stubbed in its last request. None more while
    /// the rounds fit `limit`; else more, one at a time, until they fit and at least `cloudClearingStep` tokens are freed.
    /// When stubbing all but the newest `keptResults` cannot free that much, none more.
    static func cloudStubs(_ rounds: [[Result]], sent: Int, limit: Int, tokens: ([[Result]]) -> Int) -> Int {
        let before = tokens(stubbing(rounds, oldest: sent))
        guard before > limit else { return sent }
        let most = max(rounds.joined().count - keptResults, sent)
        var count = sent
        while count < most {
            count += 1
            let after = tokens(stubbing(rounds, oldest: count))
            if after <= limit, before - after >= cloudClearingStep { return count }
        }
        return before - tokens(stubbing(rounds, oldest: most)) >= cloudClearingStep ? most : sent
    }

    /// The rounds with results stubbed in clearing order, one at a time, until `fits` says yes or only the newest
    /// `keptResults` are left whole.
    static func cleared(_ rounds: [[Result]], fits: ([[Result]]) -> Bool) -> [[Result]] {
        var rounds = rounds
        for (round, index) in clearingOrder(rounds) where !fits(rounds) {
            rounds[round][index] = stubbed(rounds[round][index])
        }
        return rounds
    }
}

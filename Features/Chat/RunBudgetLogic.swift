import Foundation

enum RunBudgetLogic {
    /// The fewest tokens one cloud clearing frees: each clearing breaks the provider's prompt cache from that point.
    static let cloudClearingStep = 8_000

    struct Result: Equatable, Sendable {
        let name: String
        let argumentsJSON: String
        let text: String
        var isError = false
    }

    static let keptResults = 3

    static func resultCap(window: Int, left: Int) -> Int {
        min(window > 4096 ? 800 : 400, max(left, 0) / 3)
    }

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

    static func stub(_ result: Result) -> String {
        let arguments = JSONValue.parse(result.argumentsJSON)
        let target = arguments?["url"]?.string ?? arguments?["query"]?.string
        return stubStart + "\(result.name)\(target.map { " " + $0 } ?? ""), \(result.text.count) characters]"
    }

    static func isStub(_ text: String) -> Bool { text.hasPrefix(stubStart) }

    private static func clearingOrder(_ rounds: [[Result]]) -> [(round: Int, index: Int)] {
        let positions = rounds.indices.flatMap { round in rounds[round].indices.map { (round: round, index: $0) } }.dropLast(keptResults)
        let isError = { (position: (round: Int, index: Int)) in rounds[position.round][position.index].isError }
        return positions.filter { !isError($0) } + positions.filter(isError)
    }

    private static func stubbed(_ result: Result) -> Result {
        Result(name: result.name, argumentsJSON: result.argumentsJSON, text: stub(result), isError: result.isError)
    }

    static func stubbing(_ rounds: [[Result]], oldest count: Int) -> [[Result]] {
        var rounds = rounds
        for (round, index) in clearingOrder(rounds).prefix(count) {
            rounds[round][index] = stubbed(rounds[round][index])
        }
        return rounds
    }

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

    static func cleared(_ rounds: [[Result]], fits: ([[Result]]) -> Bool) -> [[Result]] {
        var rounds = rounds
        for (round, index) in clearingOrder(rounds) where !fits(rounds) {
            rounds[round][index] = stubbed(rounds[round][index])
        }
        return rounds
    }
}

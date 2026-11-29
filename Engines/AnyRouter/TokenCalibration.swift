import Foundation
import Synchronization

/// How far the cloud's token estimate is from what the provider counted (agent v2 U19). After each round the engine
/// keeps, per model, the round's real prompt tokens over its estimate of that request, and scales the next estimate by it.
/// The estimate counts no tool schemas and no tokenizer, so the ratio takes both in.
final class TokenCalibration: Sendable {
    /// A ratio outside this is a counting mistake rather than a tokenizer's difference, and is held to the nearer end.
    static let range = 0.25...4.0

    private let ratios = Mutex<[String: Double]>([:])

    /// One round of `model` was estimated at `estimate` tokens and the provider counted `real`. Rounds without a count
    /// change nothing.
    func record(real: Int, estimate: Int, for model: String) {
        guard real > 0, estimate > 0 else { return }
        let ratio = min(max(Double(real) / Double(estimate), Self.range.lowerBound), Self.range.upperBound)
        ratios.withLock { $0[model] = ratio }
    }

    /// `estimate` scaled by the last ratio of `model`, rounded up; as it is before the first counted round.
    func scaled(_ estimate: Int, for model: String) -> Int {
        guard let ratio = ratios.withLock({ $0[model] }) else { return estimate }
        return Int((Double(estimate) * ratio).rounded(.up))
    }
}

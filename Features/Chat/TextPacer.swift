import Foundation

struct TextPacer: Equatable {
    static let minRate = 45.0
    static let catchUp = 0.4
    /// The longest gap one tick counts, so a pause (a tool call, a suspended app) does not release a burst.
    static let maxStep = 0.1

    var smooth: Bool
    private var pending = ""
    private var credit = 0.0
    private var lastTick: TimeInterval?
    private var started = false

    init(smooth: Bool = true) {
        self.smooth = smooth
    }

    var hasPending: Bool { !pending.isEmpty }

    mutating func add(_ piece: String, now: TimeInterval) -> String? {
        pending += piece
        guard !started else { return nil }
        started = true
        lastTick = now
        return flush()
    }

    mutating func tick(now: TimeInterval) -> String? {
        defer { lastTick = now }
        guard !pending.isEmpty else {
            credit = 0
            return nil
        }
        guard smooth else { return flush() }
        let step = min(max(now - (lastTick ?? now), 0), Self.maxStep)
        credit += max(Self.minRate, Double(pending.count) / Self.catchUp) * step
        let count = Int(credit)
        guard count > 0 else { return nil }
        credit -= Double(count)
        let shown = String(pending.prefix(count))
        pending.removeFirst(shown.count)
        return shown
    }

    /// Whatever is held back. Call before any other event and when the stream ends, so nothing is lost or reordered.
    mutating func flush() -> String? {
        defer {
            pending = ""
            credit = 0
        }
        return pending.isEmpty ? nil : pending
    }
}

@MainActor
final class PacedText {
    private var pacer: TextPacer
    private let clock: () -> TimeInterval
    private let show: (String) -> Void
    private var ticker: Task<Void, Never>?

    init(smooth: Bool, clock: @escaping () -> TimeInterval, show: @escaping (String) -> Void) {
        pacer = TextPacer(smooth: smooth)
        self.clock = clock
        self.show = show
    }

    func start() {
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, !Task.isCancelled else { return }
                if let text = self.pacer.tick(now: self.clock()) { self.show(text) }
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
    }

    func add(_ piece: String) {
        if let text = pacer.add(piece, now: clock()) { show(text) }
    }

    func flush() {
        if let text = pacer.flush() { show(text) }
    }
}

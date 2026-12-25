import Foundation

struct ReasoningTrace: Codable, Equatable, Sendable {
    var text: String
    var durationMs: Int?
}

struct ReasoningSplitter: Equatable {
    struct Output: Equatable {
        var reasoning = ""
        var text = ""
    }

    private enum State { case start, thinking, answer }
    static let open = "<think>"
    private static let close = "</think>"

    private var state = State.start
    private var held = ""
    private var trimsLead = false

    mutating func feed(_ piece: String) -> Output {
        var output = Output()
        var buffer = held + piece
        held = ""
        var finished = false
        while !finished {
            switch state {
            case .start:
                let lead = buffer.drop(while: \.isWhitespace)
                if lead.hasPrefix(Self.open) {
                    buffer = String(lead.dropFirst(Self.open.count))
                    state = .thinking
                } else if lead.isEmpty || Self.open.hasPrefix(lead) {
                    held = buffer
                    finished = true
                } else {
                    state = .answer
                }
            case .thinking:
                if let range = buffer.range(of: Self.close) {
                    output.reasoning += buffer[..<range.lowerBound]
                    buffer = String(buffer[range.upperBound...])
                    state = .answer
                    trimsLead = true
                } else {
                    let keep = Self.partialTag(Self.close, endingIn: buffer)
                    output.reasoning += buffer.dropLast(keep)
                    held = String(buffer.suffix(keep))
                    finished = true
                }
            case .answer:
                var text = buffer
                if trimsLead {
                    text = String(buffer.drop(while: \.isWhitespace))
                    if !text.isEmpty { trimsLead = false }
                }
                output.text += text
                finished = true
            }
        }
        return output
    }

    static func answer(_ text: String) -> String {
        var splitter = ReasoningSplitter()
        return splitter.feed(text).text + splitter.finish().text
    }

    /// The end of a round that calls tools: the next round can open a block of its own. Space before the first word goes
    /// on waiting for it.
    mutating func endRound() -> Output {
        if state == .start, held.allSatisfy(\.isWhitespace) { return Output() }
        let rest = finish()
        state = .start
        return rest
    }

    mutating func finish() -> Output {
        defer { held = "" }
        return state == .thinking ? Output(reasoning: held) : Output(text: held)
    }

    private static func partialTag(_ tag: String, endingIn text: String) -> Int {
        var length = min(tag.count - 1, text.count)
        while length > 0 {
            if text.hasSuffix(tag.prefix(length)) { return length }
            length -= 1
        }
        return 0
    }
}

/// The thought of one reply. A reply that calls tools thinks in several rounds: they are kept apart by a blank line, and
/// the time is the sum of them, without the tools in between.
struct ReasoningRecorder: Equatable {
    private var text = ""
    /// When the round that thinks now began, nil between rounds.
    private var startedAt: TimeInterval?
    private var spent: TimeInterval = 0
    private var isNewRound = false

    mutating func add(_ piece: String, at time: TimeInterval) {
        guard !piece.isEmpty else { return }
        if startedAt == nil { startedAt = time }
        if isNewRound { text += ReasoningLogic.gap(after: text) }
        isNewRound = false
        text += piece
    }

    mutating func end(at time: TimeInterval) {
        guard let began = startedAt else { return }
        spent += max(0, time - began)
        startedAt = nil
    }

    /// The model called a tool: what it thinks next is a new paragraph.
    mutating func endRound(at time: TimeInterval) {
        end(at: time)
        isNewRound = true
    }

    var hasEnded: Bool { !text.isEmpty && startedAt == nil }

    var trace: ReasoningTrace? {
        guard !text.isEmpty else { return nil }
        return ReasoningTrace(text: text, durationMs: startedAt == nil ? Int((spent * 1000).rounded()) : nil)
    }
}

enum ReasoningLogic {
    static func title(durationMs: Int?, isStreaming: Bool) -> String {
        if isStreaming { return String(localized: "Thinking…") }
        guard let durationMs else { return String(localized: "Thought") }
        return String(localized: "Thought for \(duration(durationMs))")
    }

    static func duration(_ ms: Int) -> String {
        let seconds = max(1, Int((Double(ms) / 1000).rounded()))
        if seconds < 60 { return "\(seconds)s" }
        let rest = seconds % 60
        return rest == 0 ? "\(seconds / 60)m" : "\(seconds / 60)m \(rest)s"
    }

    /// What goes between the words of two rounds, so they do not run into each other.
    static func gap(after text: String) -> String {
        text.last.map { $0.isWhitespace ? "" : "\n\n" } ?? ""
    }
}

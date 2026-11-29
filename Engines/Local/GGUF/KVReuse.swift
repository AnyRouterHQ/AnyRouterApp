import Foundation

/// What a kept llama.cpp context holds, one entry per cell (agent v2 U11). A photo fills `count` cells with
/// `KVLedger.imageCell` and takes `nPos` positions: models with M-RoPE (Qwen) give a photo fewer positions than cells.
struct KVLedger: Equatable, Sendable {
    /// What an image cell holds in `tokens`. Never compared: photos match by their span.
    static let imageCell: Int32 = -1

    struct ImageSpan: Equatable, Sendable {
        var start: Int
        var count: Int
        var nPos: Int
        /// The sha256 of the photo's bytes (agent v2 U13).
        var id: String
    }

    var tokens: [Int32] = []
    var spans: [ImageSpan] = []

    mutating func append(image id: String, count: Int, nPos: Int) {
        spans.append(ImageSpan(start: tokens.count, count: count, nPos: nPos, id: id))
        tokens += repeatElement(Self.imageCell, count: count)
    }

    /// The position of cell `index`, which is not inside a photo: llama.cpp removes and reads by position.
    func position(at index: Int) -> Int {
        spans.reduce(index) { $1.start < index ? $0 - $1.count + $1.nPos : $0 }
    }

    fileprivate func span(startingAt index: Int) -> ImageSpan? {
        spans.first { $0.start == index }
    }

    /// `index`, or the start of the photo it falls inside.
    fileprivate func boundary(atOrBefore index: Int) -> Int {
        spans.first { $0.start < index && index < $0.start + $0.count }?.start ?? index
    }
}

/// How much of a kept context the next prompt can reuse, the way llama-server reuses a slot.
enum KVReuse {
    enum Plan: Equatable, Sendable {
        /// The memory holds a prefix of the prompt: read the prompt from this cell on.
        case append(from: Int)
        /// Remove the memory from this cell on, then read the prompt from there.
        case trim(to: Int)
        /// Nothing to reuse: clear the memory and read the whole prompt.
        case reset
    }

    /// `resumableAt`, when given, lists the only cells a prompt can be read from (mtmd reads a chunk whole).
    static func plan(cached: KVLedger, next: KVLedger, resumableAt starts: [Int]? = nil) -> Plan {
        var shared = commonPrefix(cached, next)
        // The last prompt token must be read again: its logits give the first token of the answer.
        if shared == next.tokens.count { shared = next.boundary(atOrBefore: shared - 1) }
        if let starts { shared = starts.last { $0 <= shared } ?? 0 }
        if shared == 0 { return .reset }
        return shared == cached.tokens.count ? .append(from: shared) : .trim(to: shared)
    }

    /// Positions `LlamaModel` checks a resume against: the model's sliding window, or 0 for a recurrent or hybrid model.
    /// The lowest position a hybrid memory holds is its recurrent state's, the last one it read, not the start of its
    /// window, so the check would clear the memory before every append. LFM3 (convolutions and sliding-window attention)
    /// read each turn whole that way. A hybrid memory resumes only at its end or where llama.cpp can roll its recurrent
    /// state back, a few cells inside its last batch, and its window still holds there. llama-server's `n_swa_reuse` makes
    /// the same choice.
    static func checkedWindow(_ window: Int, kind: LlamaModel.CacheKind) -> Int {
        kind == .hybrid ? 0 : window
    }

    /// Cells the two ledgers share from the start. A photo matches only a photo with the same id, count and positions, and
    /// the prefix never ends inside one.
    static func commonPrefix(_ a: KVLedger, _ b: KVLedger) -> Int {
        let limit = min(a.tokens.count, b.tokens.count)
        var index = 0
        while index < limit {
            let left = a.span(startingAt: index), right = b.span(startingAt: index)
            if left == nil, right == nil {
                guard a.tokens[index] == b.tokens[index] else { return index }
                index += 1
            } else {
                guard let left, left == right else { return index }
                index += left.count
            }
        }
        return index
    }
}

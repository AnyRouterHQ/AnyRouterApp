import Testing
@testable import AnyRouter

/// Agent v2 U11: how much of a kept llama.cpp context the next prompt reuses. A wrong answer here is a wrong reply: the
/// model would read a prompt that is not the one the app sent.
struct KVReuseTests {
    private enum Part {
        case text([Int32])
        case photo(String, count: Int, nPos: Int)
    }

    private func ledger(_ parts: Part...) -> KVLedger {
        var ledger = KVLedger()
        for part in parts {
            switch part {
            case .text(let tokens): ledger.tokens += tokens
            case .photo(let id, let count, let nPos): ledger.append(image: id, count: count, nPos: nPos)
            }
        }
        return ledger
    }

    /// LFM3 has convolution layers and sliding-window attention. The lowest position of its memory is the convolution
    /// state's, the last one read, so checking it against the window cleared the memory before every append: model-smoke
    /// on dd7a7ef read 1.00 of each prompt on turns 2 and 3 while the plan was an append.
    @Test func aHybridModelSkipsTheSlidingWindowCheck() {
        #expect(KVReuse.checkedWindow(256, kind: .hybrid) == 0)
        #expect(KVReuse.checkedWindow(512, kind: .slidingWindow) == 512)
        #expect(KVReuse.checkedWindow(0, kind: .dense) == 0)
    }

    @Test func aPromptThatExtendsTheCacheReadsOnlyTheNewPart() {
        #expect(KVReuse.plan(cached: ledger(.text([1, 2, 3])), next: ledger(.text([1, 2, 3, 4, 5]))) == .append(from: 3))
    }

    /// The next turn renders the last reply a little differently from the tokens the model sampled.
    @Test func aPromptThatLeavesTheCacheTrimsBackToWhereTheyDiffer() {
        #expect(KVReuse.plan(cached: ledger(.text([1, 2, 3, 9, 9])), next: ledger(.text([1, 2, 3, 4]))) == .trim(to: 3))
    }

    /// `PromptBuilder.trimmed` dropped the oldest turn, or the cache is empty: nothing is shared.
    @Test func nothingSharedResets() {
        #expect(KVReuse.plan(cached: ledger(.text([7, 8, 9])), next: ledger(.text([1, 2]))) == .reset)
        #expect(KVReuse.plan(cached: KVLedger(), next: ledger(.text([1, 2]))) == .reset)
    }

    /// The last prompt token gives the logits of the first answer token, so it is always read again.
    @Test func anEqualPromptStillReadsItsLastToken() {
        #expect(KVReuse.plan(cached: ledger(.text([1, 2, 3])), next: ledger(.text([1, 2, 3]))) == .trim(to: 2))
        #expect(KVReuse.plan(cached: ledger(.text([1, 2, 3, 4])), next: ledger(.text([1, 2, 3]))) == .trim(to: 2), "a regenerate")
        #expect(KVReuse.plan(cached: ledger(.text([1])), next: ledger(.text([1]))) == .reset)
    }

    @Test func theSamePhotoIsReusedAndTheTextAfterItIsRead() {
        let cached = ledger(.text([1, 2]), .photo("a", count: 4, nPos: 4), .text([5]))
        let next = ledger(.text([1, 2]), .photo("a", count: 4, nPos: 4), .text([5, 6]))
        #expect(KVReuse.plan(cached: cached, next: next) == .append(from: 7))
    }

    /// Two photos with the same token count are told apart by id only.
    @Test func aPhotoWithAnotherIdNeverMatchesEvenWithTheSameCount() {
        let cached = ledger(.text([1, 2]), .photo("red", count: 4, nPos: 4), .text([5]))
        let next = ledger(.text([1, 2]), .photo("blue", count: 4, nPos: 4), .text([5]))
        #expect(KVReuse.commonPrefix(cached, next) == 2)
        #expect(KVReuse.plan(cached: cached, next: next) == .trim(to: 2))
        let first = ledger(.photo("red", count: 4, nPos: 4), .text([5]))
        #expect(KVReuse.plan(cached: first, next: ledger(.photo("blue", count: 4, nPos: 4), .text([5]))) == .reset)
    }

    @Test func aPhotoInPlaceOfTextNeverMatchesItsPlaceholderCells() {
        let cached = ledger(.text([1, 2, -1, -1]))
        let next = ledger(.text([1, 2]), .photo("a", count: 2, nPos: 2))
        #expect(KVReuse.commonPrefix(cached, next) == 2)
        #expect(KVReuse.commonPrefix(next, cached) == 2)
    }

    /// Reading the last token again would land inside a photo that ends the prompt: the photo is read again whole.
    @Test func aTrimNeverLandsInsideAPhoto() {
        let prompt = ledger(.text([1, 2]), .photo("a", count: 4, nPos: 4))
        #expect(KVReuse.plan(cached: prompt, next: prompt) == .trim(to: 2))
        let alone = ledger(.photo("a", count: 4, nPos: 4))
        #expect(KVReuse.plan(cached: alone, next: alone) == .reset, "a trim to the start is a reset")
    }

    /// mtmd reads a chunk whole: the reuse point moves back to the start of the chunk it falls in.
    @Test func aPromptReadByChunksResumesAtAChunkStart() {
        let cached = ledger(.text([1, 2, 3, 4, 5]))
        #expect(KVReuse.plan(cached: cached, next: ledger(.text([1, 2, 3, 4, 6, 7])), resumableAt: [0, 2, 5]) == .trim(to: 2))
        #expect(KVReuse.plan(cached: cached, next: ledger(.text([1, 2, 3, 4, 5, 6])), resumableAt: [0, 5]) == .append(from: 5))
        #expect(KVReuse.plan(cached: cached, next: ledger(.text([1, 2, 3, 4, 6])), resumableAt: [0]) == .reset)
    }

    /// With M-RoPE a photo takes fewer positions than cells, and llama.cpp removes by position.
    @Test func positionsCountAPhotoByItsPositionsNotItsCells() {
        let prompt = ledger(.text([1, 2]), .photo("a", count: 100, nPos: 10), .text([3, 4]))
        #expect(prompt.position(at: 2) == 2)
        #expect(prompt.position(at: 102) == 12)
        #expect(prompt.position(at: 103) == 13)
    }
}

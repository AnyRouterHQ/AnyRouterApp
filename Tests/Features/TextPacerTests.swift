import Foundation
import Testing
@testable import AnyRouter

struct TextPacerTests {
    /// Runs a pacer with ticks every 33 ms and returns what each tick showed.
    private func run(_ pacer: inout TextPacer, ticks: Int, from start: TimeInterval = 1.0) -> [String] {
        (1...ticks).compactMap { pacer.tick(now: start + Double($0) * 0.033) }
    }

    @Test func theFirstPieceShowsAtOnce() {
        var pacer = TextPacer()
        #expect(pacer.add("Hel", now: 1.0) == "Hel")
        #expect(pacer.add("lo", now: 1.0) == nil, "later pieces wait for a tick")
    }

    @Test func textFlowsInSmallSteadySteps() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add(String(repeating: "x", count: 60), now: 1.0)
        let steps = run(&pacer, ticks: 20)
        #expect(steps.count > 5, "a burst of text is spread over many ticks, not shown in one")
        #expect(steps.allSatisfy { $0.count <= 8 })
    }

    @Test func aBigBacklogCatchesUpWithinAboutASecondAndAHalf() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add(String(repeating: "x", count: 2000), now: 1.0)
        let shown = run(&pacer, ticks: 45).joined()
        #expect(shown.count > 1900, "1.5 s of ticks shows almost all of it")
    }

    @Test func aSlowStreamStillAdvancesAtTheMinimumRate() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add("abcdefghij", now: 1.0)
        #expect(run(&pacer, ticks: 10).joined().count >= 10, "ten characters show within a third of a second")
    }

    @Test func aLongPauseDoesNotReleaseABurst() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add(String(repeating: "x", count: 20), now: 1.0)
        let shown = pacer.tick(now: 31.0)
        #expect((shown?.count ?? 0) <= 5)
    }

    @Test func nothingIsLostOrReorderedAcrossTicksAndFlush() {
        var pacer = TextPacer()
        var shown = ""
        var now = 1.0
        for index in 0..<300 {
            now += 0.004
            if let text = pacer.add("\(index) ", now: now) { shown += text }
            if index % 8 == 0, let text = pacer.tick(now: now) { shown += text }
            if index == 150, let text = pacer.flush() { shown += text }
        }
        if let rest = pacer.flush() { shown += rest }
        #expect(shown == (0..<300).map { "\($0) " }.joined())
        #expect(!pacer.hasPending)
    }

    @Test func flushReturnsWhatIsHeldOnceAndNothingAfter() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add("bc", now: 1.0)
        #expect(pacer.flush() == "bc")
        #expect(pacer.flush() == nil)
        #expect(pacer.tick(now: 2.0) == nil)
    }

    @Test func graphemesAreNeverSplit() {
        var pacer = TextPacer()
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add("👨‍👩‍👧‍👦ệ👨‍👩‍👧‍👦ệ", now: 1.0)
        let steps = run(&pacer, ticks: 40)
        #expect(steps.joined() == "👨‍👩‍👧‍👦ệ👨‍👩‍👧‍👦ệ")
        #expect(steps.allSatisfy { $0.count >= 1 })
    }

    @Test func reduceMotionShowsEverythingHeldOnEachTick() {
        var pacer = TextPacer(smooth: false)
        _ = pacer.add("a", now: 1.0)
        _ = pacer.add("bcdefg", now: 1.0)
        #expect(pacer.tick(now: 1.033) == "bcdefg")
    }
}

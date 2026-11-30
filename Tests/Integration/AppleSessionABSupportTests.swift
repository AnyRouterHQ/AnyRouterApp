import XCTest

@testable import AnyRouter

final class AppleSessionABSupportTests: XCTestCase {
    typealias Rule = AppleSessionABRule

    func testMedianAndRange() {
        XCTAssertEqual(Rule.median([5, 1, 3]), 3)
        XCTAssertEqual(Rule.median([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(Rule.range([5, 1, 3]), 4)
        XCTAssertEqual(Rule.range([]), 0)
    }

    func testADropOfMoreThanTwiceTheSpreadPasses() {
        // Fresh 400, reused 300: a drop of 100. The widest arm spans 40, so the bar is 80.
        let result = Rule.result(turn: 2, reused: [290, 300, 310, 330, 295], fresh: [400, 380, 420, 405, 395])
        XCTAssertEqual(result.reusedMedian, 300)
        XCTAssertEqual(result.freshMedian, 400)
        XCTAssertEqual(result.spread, 40)
        XCTAssertEqual(result.drop, 100)
        XCTAssertTrue(result.passes)
    }

    func testADropWithinTwiceTheSpreadFailsAsDoesASlowerReuse() {
        XCTAssertFalse(Rule.result(turn: 2, reused: [290, 300, 310, 330, 295], fresh: [350, 330, 370, 355, 345]).passes)
        XCTAssertFalse(Rule.result(turn: 2, reused: [400, 400, 400], fresh: [300, 300, 300]).passes)
        XCTAssertFalse(Rule.result(turn: 2, reused: [300, 300, 300], fresh: [300, 300, 300]).passes, "no gain is not a gain")
    }

    func testKeepNeedsEveryTurnToPass() {
        let good = Rule.result(turn: 2, reused: [100, 100, 100], fresh: [200, 200, 200])
        let bad = Rule.result(turn: 3, reused: [200, 200, 200], fresh: [200, 200, 200])
        XCTAssertEqual(Rule.verdict([good, good]), .keep)
        XCTAssertEqual(Rule.verdict([good, bad]), .drop)
        XCTAssertEqual(Rule.verdict([]), .drop)
        XCTAssertTrue(Rule.summary([good, bad], verdict: .drop).hasSuffix("Verdict: drop."))
    }
}

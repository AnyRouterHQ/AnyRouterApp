import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct RichStateStoreTests {
    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "rich-state-\(UUID().uuidString)")) }

    @Test func aTickStaysAfterARestartAndASecondTapTakesItBack() throws {
        let defaults = try defaults()
        let store = RichStateStore(defaults: defaults)
        store.toggle(2, of: "a#0")
        store.toggle(0, of: "a#0")
        store.toggle(1, of: "b#0")
        #expect(RichStateStore(defaults: defaults).rows(of: "a#0") == [0, 2])
        store.toggle(2, of: "a#0")
        store.toggle(0, of: "a#0")
        #expect(RichStateStore(defaults: defaults).rows(of: "a#0").isEmpty)
        #expect(RichStateStore(defaults: defaults).rows(of: "b#0") == [1])
    }

    @Test func theCardsTouchedLongestAgoAreForgottenFirst() throws {
        let store = RichStateStore(defaults: try defaults())
        for card in 0..<RichStateStore.limit { store.set([1], of: "\(card)") }
        store.set([1, 2], of: "0")
        store.set([1], of: "new")
        #expect(store.rows(of: "0") == [1, 2])
        #expect(store.rows(of: "1").isEmpty)
        #expect(store.rows(of: "new") == [1])
    }

    @Test func aCardNobodyTouchedHasNothingTicked() {
        #expect(RichStateStore.shared.rows(of: "none").isEmpty)
    }

    @Test func brokenDataStartsEmpty() throws {
        let defaults = try defaults()
        defaults.set(Data("no".utf8), forKey: RichStateStore.defaultsKey)
        #expect(RichStateStore(defaults: defaults).rows(of: "a").isEmpty)
    }
}

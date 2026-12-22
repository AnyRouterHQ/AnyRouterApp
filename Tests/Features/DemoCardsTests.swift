import Testing
@testable import AnyRouter

/// The demo chat is what the screenshots show, so each kind is in it and is a card there.
struct DemoCardsTests {
    @Test func theDemoChatHasACardOfEachKindAndNoBrokenOne() {
        var kinds: Set<RichCard.Kind> = []
        for block in DemoCards.turns.flatMap({ RichBlocks.split($0.answer) }) where RichBlocks.isCard(block) {
            guard case .card(let card, isWhole: true) = RichBlocks.read(block, isLive: false) else {
                Issue.record("shown as text: \(block)")
                continue
            }
            kinds.insert(card.kind)
        }
        #expect(kinds == Set(RichCard.Kind.allCases))
    }
}

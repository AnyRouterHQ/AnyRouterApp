import Foundation
import Testing
@testable import AnyRouter

/// Cards inside a whole reply: finding them, reading them while they arrive, and the text shown when one is broken.
struct RichBlocksTests {
    private let figures = #"{"kind":"figures","title":"Trip","items":[{"label":"nights","value":"3"},{"label":"for two","value":"€412"}]}"#

    private func fence(_ json: String) -> String { "```card\n\(json)\n```" }

    private func live(_ json: String) -> RichBlocks.Reading { RichBlocks.read("```card\n" + json, isLive: true) }

    // MARK: Finding

    @Test func aCardIsItsOwnBlockAlsoWithoutBlankLinesAroundIt() {
        let card = fence(figures)
        #expect(RichBlocks.split("Here:\n\(card)\nEnjoy.") == ["Here:", card, "Enjoy."])
        #expect(RichBlocks.split("1. One\n\n   ```card\n\(figures)\n   ```\n\nEnd") == ["1. One\n", "   ```card\n\(figures)\n   ```", "End"])
        #expect(RichBlocks.split(card + "\n" + card) == [card, card])
    }

    @Test func aReplyWithoutACardSplitsAsBefore() {
        let reply = "# Cards\n\nA card game.\n\n```swift\nlet card = 1\n\nlet b = 2\n```\n\n- a\n\n- b"
        #expect(RichBlocks.split(reply) == MarkdownBlocks.split(reply))
        #expect(!RichBlocks.split(reply).contains(where: RichBlocks.isCard))
    }

    @Test func aCardShownInsideACodeBlockStaysCode() {
        let reply = "~~~markdown\n\(fence(figures))\n~~~"
        #expect(RichBlocks.split(reply) == [reply])
        #expect(!RichBlocks.isCard(reply))
    }

    @Test func onlyTheNameCardMakesACard() {
        for name in ["cards", "json", "card facts", ""] { #expect(!RichBlocks.isCard("```\(name)\n\(figures)\n```")) }
        #expect(RichBlocks.isCard("~~~card\n\(figures)\n~~~"))
    }

    @Test func aReplyGetsAFewCardsAndTheRestAsText() {
        let reply = Array(repeating: fence(figures), count: 10).joined(separator: "\n\n")
        let blocks = RichBlocks.split(reply)
        #expect(blocks.count == 10)
        #expect(blocks.map(RichBlocks.isCard) == Array(repeating: true, count: 8) + [false, false])
        #expect(blocks.last == "Trip\n\nnights: 3\n\nfor two: €412")
    }

    @Test func aBlockNeverChangesOnceAnotherFollowsIt() {
        let reply = "Here:\n\(fence(figures))\nThen:\n\n- [ ] a\n- [x] b\n\n\(fence(#"{"kind":"draft","text":"a\nb"}"#))\nEnd"
        let final = RichBlocks.split(reply)
        #expect(final.count == 6)
        for end in reply.indices {
            let settled = RichBlocks.split(String(reply[...end])).dropLast()
            #expect(Array(final.prefix(settled.count)) == Array(settled))
        }
    }

    // MARK: Arriving

    @Test func aCardGrowsOneItemAtATimeAndShowsNoHalfValue() {
        #expect(live("") == .waiting)
        #expect(live(#"{"ty"#) == .waiting)
        #expect(live(#"{"kind":"fig"#) == .waiting)
        #expect(live(#"{"kind":"figures","title":"Tr"#) == .card(RichCard(title: nil, content: .figures([])), isWhole: false))
        #expect(live(#"{"kind":"figures","title":"Trip","items":[{"label":"for two","value":"€4"#)
            == .card(RichCard(title: "Trip", content: .figures([RichCard.Figure(value: "", label: "for two")])), isWhole: false))
        #expect(live(#"{"kind":"figures","title":"Trip","items":[{"label":"for two","value":"€412"},{"la"#)
            == .card(RichCard(title: "Trip", content: .figures([RichCard.Figure(value: "€412", label: "for two")])), isWhole: false))
        #expect(live(#"{"kind":"checklist","items":[{"text":"Pass"#) == .card(RichCard(title: nil, content: .checklist([])), isWhole: false))
    }

    /// The reader sees no error, no JSON and no row that goes away again, at any point of the stream.
    @Test(arguments: [
        #"{"kind":"figures","title":"Trip","source":"web_fetch","items":[{"label":"for two","value":"€412","change":"€88 left"},{"label":"Nights","value":3}]}"#,
        #"{"kind":"table","columns":["","Go","Rust"],"rows":[["Speed","Fast","Faster"],["Size","Small",null]]}"#,
        #"{"kind":"checklist","v":1,"items":["a, b",{"text":"c \"d\"","done":true}]}"#,
        #"{"kind":"timeline","entries":[{"title":"Pack","when":"09:00","detail":"Two bags\u0021"},"Leave"]}"#,
        #"{"kind":"chart","style":"line","unit":"km","points":[{"label":"Mon","value":5.5},{"label":"Tue","value":-7}]}"#,
        #"{"kind":"choice","question":"Where?","many":false,"options":["Hue",{"title":"Hanoi","suggested":true}]}"#,
        #"{"kind":"digest","items":[{"title":"Tram 28","url":"https://a.example/1"},"https://b.example/2"]}"#,
        #"{"kind":"draft","title":"Email","text":"Hi Ana,\n\n\"Friday\" is fine \u00e0 9h.\\"}"#,
    ])
    func everyStartOfAGoodCardWaitsOrShowsPartOfIt(json: String) throws {
        let whole = try #require(RichCard.decode(json))
        var rows = 0
        for end in json.indices {
            switch live(String(json[...end])) {
            case .waiting: #expect(rows == 0, "a card does not go back to waiting: \(json[...end])")
            case .text(let text): Issue.record("shown as text: \(text)")
            case .card(let card, let isWhole):
                #expect(!isWhole)
                #expect(size(card) >= rows, "a row went away: \(json[...end])")
                rows = size(card)
            }
        }
        #expect(rows == size(whole))
        #expect(RichBlocks.read(fence(json), isLive: true) == .card(whole, isWhole: true))
    }

    private func size(_ card: RichCard) -> Int {
        switch card.content {
        case .checklist(let checks): checks.count
        case .choice(let choice): choice.options.count
        case .table(let cells): cells.rows.count
        case .chart(let graph): graph.points.count
        case .figures(let figures): figures.count
        case .draft(let text): text.count
        case .timeline(let entries): entries.count
        case .digest(let articles): articles.count
        }
    }

    @Test func aDraftShowsWhileItIsWrittenWithoutHalfAnEscape() {
        func draft(_ text: String) -> RichBlocks.Reading { .card(RichCard(title: nil, content: .draft(text)), isWhole: false) }
        #expect(live(#"{"kind":"draft","text":"Hi An"#) == draft("Hi An"))
        #expect(live(#"{"kind":"draft","text":"Hi\"#) == draft("Hi"))
        #expect(live(#"{"kind":"draft","text":"Hi\u00"#) == draft("Hi"))
        #expect(live(#"{"kind":"draft","text":"Hi\n\"Ana"#) == draft("Hi\n\"Ana"))
    }

    // MARK: Broken

    @Test func aBlockThatWasCutOffShowsItsWords() {
        let cut = "```card\n" + #"{"kind":"figures","title":"Trip","items":[{"label":"nights","value":"3"},{"label":"for t"#
        #expect(RichBlocks.read(cut, isLive: false) == .text("Trip\n\nnights: 3\n\nfor t"))
    }

    @Test(arguments: [
        (#"{"kind":"weather","v":1,"city":"Hue","temp":31,"sunny":true}"#, "city: Hue\n\ntemp: 31"),
        (#"{"kind":"figures","source":"web_fetch","items":[{"label":"Dates","value":"May"},]"#, "Dates: May"),
        (#"{kind: "checklist", items: ["Pack", "Leave"]}"#, "Pack\n\nLeave"),
        ("Sorry, no card.", "Sorry, no card."),
        ("{}", "{}"),
        (#"{"kind":"draft","text":"Hi\nAna"#, "Hi\nAna"),
        (#"{"kind":"checklist","v":9,"items":["New"]}"#, "New"),
        (#"{"kind":"timeline","entries":[{"when":"Fri","title":"Train","detail":"9:30"},7,{}],"x":[[]]}"#, "Fri: Train\n\n9:30\n\n7"),
        (#"{"text":"a\"#, #"a\"#),
    ])
    func aBlockThatIsNoCardShowsItsWordsWithoutTheJSON(json: String, text: String) {
        #expect(RichBlocks.read(fence(json), isLive: true) == .text(text))
    }

    /// Every one-character damage and every cut of a card, live and finished: something always shows, and nothing traps.
    @Test func aDamagedCardAlwaysShowsSomething() {
        let json = #"{"kind":"figures","title":"a \"b\" \u00e9\\","items":[{"label":"Seat","value":-4.5e1,"change":"x"}]}"#
        for index in json.indices {
            for damage in ["", "\"", "\\", "{", "]", ",", "\n", "“", "\u{0}"] {
                let start = String(json[..<index]) + damage
                let damaged = start + String(json[json.index(after: index)...])
                for block in [fence(damaged), "```card\n" + damaged, "```card\n" + start] {
                    for isLive in [true, false] {
                        guard case .text(let text) = RichBlocks.read(block, isLive: isLive) else { continue }
                        #expect(!text.isEmpty || start.allSatisfy(\.isWhitespace), "nothing shows for: \(block)")
                    }
                }
            }
        }
    }

    @Test func anUnknownKindIsTextAsSoonAsItIsKnown() {
        #expect(live(#"{"kind":"weather","city":"Hue","#) == .text("city: Hue"))
    }

    // MARK: Task lists

    @Test func aMarkdownTaskListIsAChecklist() {
        let block = "- [ ] Passport\n- [x] **Charger**"
        #expect(RichBlocks.isCard(block))
        #expect(RichBlocks.read(block, isLive: false) == .card(RichCard(title: nil, content: .checklist([
            RichCard.Check(text: "Passport"), RichCard.Check(text: "Charger", isDone: true),
        ])), isWhole: true))
        #expect(RichBlocks.isCard("- [ ] Passport\n- ["), "the next task is still arriving")
    }

    @Test(arguments: ["- a\n- b", "- [ ] a\n- b\n- [ ] c", "- [ ] a\n  - [ ] b", "- [ ] see [the docs](https://example.com)", "- [x](https://example.com)", "-", ""])
    func anyOtherListStaysMarkdown(block: String) {
        #expect(!RichBlocks.isCard(block))
    }

    // MARK: As text

    @Test func aReplyIsCopiedWithoutItsJSON() {
        let reply = "Here:\n\(fence(figures))\n\n" + fence(#"{"kind":"weather","city":"Hue"}"#)
        #expect(RichBlocks.markdown(reply) == "Here:\n\n**Trip**\n\n3 nights, €412 for two\n\ncity: Hue")
        #expect(RichBlocks.markdown("a\n\n\nb") == "a\n\n\nb", "a reply without a card is copied as it is")
    }
}

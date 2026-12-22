import Foundation
import Testing
@testable import AnyRouter

/// What a model may write in a card, and what it may not.
struct RichCardTests {
    private func content(_ json: String) -> RichCard.Content? { RichCard.decode(json)?.content }

    @Test func aChecklistTakesPlainStringsAndDoneItems() {
        let card = RichCard.decode(#"{"kind":"checklist","v":1,"title":"Pack","items":["Passport",{"text":"Charger","done":true}]}"#)
        #expect(card == RichCard(title: "Pack", content: .checklist([
            RichCard.Check(text: "Passport"), RichCard.Check(text: "Charger", isDone: true),
        ])))
    }

    @Test func aChoiceHasAQuestionAndSuggestsOneOptionAtMost() {
        let json = #"""
            {"kind":"choice","question":"Which train?","many":true,"options":["Bus",{"title":"Fast","detail":"2 h, €26","suggested":true},
             {"title":"Slow","suggested":true}]}
            """#
        #expect(RichCard.decode(json) == RichCard(title: "Which train?", content: .choice(RichCard.Choice(options: [
            RichCard.Choice.Option(title: "Bus"), RichCard.Choice.Option(title: "Fast", detail: "2 h, €26", isSuggested: true),
            RichCard.Choice.Option(title: "Slow"),
        ], takesMany: true))))
    }

    @Test func aTableHasOneCellForEachColumn() {
        let json = #"{"kind":"table","columns":["",{"name":"Go"},"Rust"],"rows":[["Speed","Fast",3],["Build",null]]}"#
        #expect(content(json) == .table(RichCard.Cells(columns: ["", "Go", "Rust"], rows: [["Speed", "Fast", "3"], ["Build", "", ""]])))
        #expect(content(#"{"kind":"table","columns":["","Go"],"rows":[["a","b","c"]]}"#) == nil, "a cell with no column would be lost")
    }

    @Test func columnsOfNumbersLineUpAtTheirEnd() {
        let cells = RichCard.Cells(columns: ["Year", "Takes", "From", "Note", "None"], rows: [
            ["2021", "2 h", "€26", "2 stops", ""], ["2022", "3 h", "-€1.5", "direct", ""],
        ])
        #expect(cells.numbered == [1, 2])
        #expect(cells.pasted == "Year\tTakes\tFrom\tNote\tNone\n2021\t2 h\t€26\t2 stops\t\n2022\t3 h\t-€1.5\tdirect\t")
    }

    /// Pasted in a spreadsheet, a formula could send the sheet away.
    @Test(arguments: [
        ("=HYPERLINK(\"https://evil.example\")", true), ("+1+2", true), ("-2+cmd|x", true), ("@SUM(A1)", true), ("-", true),
        ("-7", false), ("+3.5%", false), ("-€1,200.50", false), ("-12 €", false), ("2 stops", false), ("a=b", false), ("", false),
    ])
    func aCopiedCellIsNoFormula(cell: String, isQuoted: Bool) {
        let cells = RichCard.Cells(columns: ["Name", cell], rows: [["x", cell]])
        let copied = isQuoted ? "'" + cell : cell
        #expect(cells.pasted == "Name\t\(copied)\nx\t\(copied)")
    }

    @Test func aChartReadsNumbersAlsoInQuotes() {
        let json = #"{"kind":"chart","style":"line","unit":"km","points":[{"label":"Mon","value":5.5},{"label":"Tue","value":"-7"}]}"#
        let graph = RichCard.Graph(style: .line, unit: "km", points: [
            RichCard.Graph.Point(label: "Mon", value: 5.5), RichCard.Graph.Point(label: "Tue", value: -7),
        ])
        #expect(content(json) == .chart(graph))
        #expect(graph.text(2) == 2.0.formatted(.number.precision(.fractionLength(1))), "2.0 beside 5.5")
    }

    @Test(arguments: [#""a lot""#, #""nan""#, #""inf""#, "1e300", "true", "null"])
    func aChartWithAValueThatCannotBeDrawnIsNoCard(value: String) {
        #expect(content(#"{"kind":"chart","points":[{"label":"a","value":1},{"label":"b","value":\#(value)}]}"#) == nil)
    }

    @Test func barsWithLongNamesLieOnTheirSide() {
        func graph(_ style: RichCard.Graph.Style, _ labels: [String]) -> RichCard.Graph {
            RichCard.Graph(style: style, points: labels.map { RichCard.Graph.Point(label: $0, value: 1) })
        }
        #expect(graph(.bar, ["Hue", "Ho Chi Minh City"]).isSideways)
        #expect(!graph(.bar, ["2021", "2022"]).isSideways)
        #expect(!graph(.line, ["January", "February"]).isSideways, "time runs from left to right")
        #expect(!graph(.bar, Array(repeating: "Ho Chi Minh City", count: 13)).isSideways, "it would be taller than the screen")
    }

    @Test func aChartIsCopiedAsATable() {
        let graph = RichCard.Graph(style: .bar, unit: "km", points: [RichCard.Graph.Point(label: "Mon", value: 5), RichCard.Graph.Point(label: "Tue", value: 7)])
        #expect(graph.cells.pasted == "\tkm\nMon\t5\nTue\t7")
    }

    @Test func figuresAreAValueWithItsLabel() {
        let json = #"{"kind":"figures","items":[{"value":"€412","label":"for two","change":"€88 left"},{"value":4,"label":"days"}]}"#
        #expect(content(json) == .figures([
            RichCard.Figure(value: "€412", label: "for two", change: "€88 left"), RichCard.Figure(value: "4", label: "days"),
        ]))
    }

    @Test func aDraftIsKeptWordForWord() {
        let json = #"{"kind":"draft","title":"Email","text":"Hi Ana,\n\n**Friday** works.\n"}"#
        #expect(content(json) == .draft("Hi Ana,\n\n**Friday** works."))
    }

    @Test func aTimelineEntryNeedsOnlyItsTitle() {
        let json = #"{"kind":"timeline","entries":["Pack",{"when":"Fri","title":"Train","detail":"Leaves 9:30","amount":"€52"},{"time":"Sat","title":"Rest"}]}"#
        #expect(content(json) == .timeline([
            RichCard.Entry(title: "Pack"), RichCard.Entry(when: "Fri", title: "Train", detail: "Leaves 9:30", amount: "€52"),
            RichCard.Entry(when: "Sat", title: "Rest"),
        ]))
    }

    @Test func aDigestIsAListOfPages() {
        let json = #"{"kind":"digest","items":["https://a.example/1",{"title":"Two","url":"https://b.example/2"}]}"#
        #expect(content(json) == .digest([
            RichCard.Article(link: "https://a.example/1"), RichCard.Article(title: "Two", link: "https://b.example/2"),
        ]))
        #expect(content(#"{"kind":"digest","items":[{"title":"Two"}]}"#) == .digest([RichCard.Article(link: "Two")]), "no search has that page")
        #expect(content(#"{"kind":"digest","items":[{"title":"Two","url":""}]}"#) == nil)
    }

    @Test(arguments: [
        "", "{", "null", "[]", #""table""#, "{}", #"{"items":["a"]}"#, #"{"kind":"weather","items":["a"]}"#, #"{"kind":7}"#,
        #"{"kind":"checklist","v":2,"items":["a"]}"#, #"{"kind":"checklist","v":0,"items":["a"]}"#,
        #"{"kind":"figures"}"#, #"{"kind":"figures","items":[]}"#, #"{"kind":"figures","items":[{"label":"a"}]}"#,
        #"{"kind":"figures","items":{"a":"b"}}"#, #"{"kind":"figures","items":[{"label":"a","value":["b"]}]}"#,
        #"{"kind":"figures","items":[{"label":"a","value":"b"}],}}"#, #"{"kind":"checklist","items":["a" "b"]}"#,
        #"{"kind":"choice","options":["only one"]}"#, #"{"kind":"draft","text":"  "}"#, #"{"kind":"timeline","entries":[""]}"#,
        #"{"kind":"chart","style":"pie","points":[{"label":"a","value":1},{"label":"b","value":2}]}"#,
        #"{"kind":"table","columns":["a"],"rows":[["b"]]}"#, #"{"kind":"table","columns":["a","b"]}"#,
    ])
    func brokenUnknownOrEmptyJSONIsNoCard(json: String) {
        #expect(RichCard.decode(json) == nil)
    }

    @Test func modelsMayCallTheKindAType() {
        #expect(content(#"{"type":"Checklist","items":["a"]}"#) == .checklist([RichCard.Check(text: "a")]))
    }

    @Test func aBlockOverALimitIsNoCardInsteadOfACutOne() {
        func checklist(_ items: [String]) -> String { #"{"kind":"checklist","items":["\#(items.joined(separator: #"",""#))"]}"# }
        func draft(_ count: Int) -> String { #"{"kind":"draft","text":"\#(String(repeating: "a", count: count))"}"# }
        #expect(content(checklist(Array(repeating: "a", count: 30))) != nil)
        #expect(content(checklist(Array(repeating: "a", count: 31))) == nil)
        #expect(content(checklist([String(repeating: "a", count: 121)])) == nil)
        #expect(content(draft(2_000)) != nil)
        #expect(content(draft(2_001)) == nil)
        #expect(content(#"{"kind":"checklist","items":["a"],"text":"\#(String(repeating: "a", count: 16_000))"}"#) == nil)
        #expect(content(String(repeating: "[", count: 15_000)) == nil, "deep nesting ends the reading, not the app")
    }

    @Test func markdownInALabelIsPlainAndAHiddenLinkShowsItsAddress() {
        #expect(RichText.plain("**Total** in `EUR`") == "Total in EUR")
        #expect(RichText.plain("see [apple.com](https://evil.example/x) now") == "see apple.com (https://evil.example/x) now")
        #expect(RichText.plain("[a **b** c](https://x.example)") == "a b c (https://x.example)", "the address shows once")
        #expect(RichText.plain("2 * 3 * 4 < 30") == "2 * 3 * 4 < 30")
        #expect(RichText.plain("two\n lines") == "two lines")
    }

    @Test func charactersThatHideOrTurnTextAreRemoved() {
        #expect(RichText.plain("Pay\u{202E}reverse\u{200B}\u{0007}") == "Payreverse")
        #expect(RichText.plain("👩‍💻 Tiếng Việt") == "👩‍💻 Tiếng Việt")
        #expect(RichText.withoutHiddenCharacters("a\n\tb\u{2066}") == "a\n\tb")
        #expect(RichText.withoutHiddenCharacters("Yes\u{E0068}\u{E0069}\u{2063}\u{200F}\u{3164}\u{00AD}") == "Yes", "words nobody can see")
        #expect(RichText.withoutHiddenCharacters("می\u{200C}خواهم ❤\u{FE0F}") == "می\u{200C}خواهم ❤\u{FE0F}", "the joiner is part of the word")
    }

    @Test func theFlagsOfEnglandScotlandAndWalesStay() {
        let flags = "🏴󠁧󠁢󠁥󠁮󠁧󠁿 🏴󠁧󠁢󠁳󠁣󠁴󠁿 🏴󠁧󠁢󠁷󠁬󠁳󠁿"
        #expect(flags.unicodeScalars.count == 23, "each flag has six hidden letters")
        #expect(RichText.plain(flags) == flags)
        #expect(RichText.plain("🏴\u{E0068}\u{E0069}\u{E007F} x") == "🏴 x", "other hidden letters go")
        #expect(RichText.plain(flags + "\u{E0068}\u{E0069}") == flags)
        #expect(RichText.plain("\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}") == "", "hidden letters without the flag")
    }

    @Test(arguments: [
        (#"{"kind":"checklist","title":"Pack","items":["a",{"text":"b","done":true}]}"#, "**Pack**\n\n- [ ] a\n- [x] b"),
        (#"{"kind":"choice","question":"Where?","options":[{"title":"Hue","detail":"2 h","suggested":true},"Hanoi"]}"#,
         "**Where?**\n\n1. Hue, 2 h (Suggested)\n2. Hanoi"),
        (#"{"kind":"table","columns":["","A"],"rows":[["x|y","1"]]}"#, "|  | A |\n| --- | --- |\n| x\\|y | 1 |"),
        (#"{"kind":"chart","title":"Runs","unit":"km","points":[{"label":"Mon","value":5},{"label":"Tue","value":7}]}"#, "Runs, km: Mon 5, Tue 7"),
        (#"{"kind":"figures","items":[{"value":"€412","label":"for two","change":"€88 left"},{"value":"4","label":"days"}]}"#,
         "€412 for two (€88 left), 4 days"),
        (#"{"kind":"draft","title":"To Ana","text":"Hi Ana"}"#, "Hi Ana"),
        (#"{"kind":"timeline","entries":[{"when":"Fri","title":"Train","amount":"€52"},"Rest"]}"#, "- Fri: Train, €52\n- Rest"),
        (#"{"kind":"digest","items":[{"title":"Tram","url":"https://a.example/1"},"https://b.example/2"]}"#,
         "- Tram: https://a.example/1\n- https://b.example/2"),
    ])
    func aCardIsReadableAsText(json: String, text: String) throws {
        let card = try #require(RichCard.decode(json))
        #expect(card.text == text)
    }
}

import Foundation
import Testing
@testable import AnyRouter

/// A card that names a tool result is checked against it, so no made-up number stands over a real source.
struct RichSourceTests {
    private func step(_ text: String, id: String = "call_1", name: String = "web_fetch", isError: Bool = false) -> ToolStep {
        ToolStep(call: ToolCall(id: id, name: name, argumentsJSON: "{}"),
                 result: ToolResult(callID: id, name: name, text: text, isError: isError))
    }

    private func figures(_ value: String, source: String?, title: String? = nil) -> RichCard {
        RichCard(title: title, source: source, content: .figures([RichCard.Figure(value: value, label: "for two")]))
    }

    @Test func aCardWithoutASourceIsShownWithoutASourceLine() {
        #expect(RichSource.check(figures("€412", source: nil), against: [step("€412")]) == .unnamed)
    }

    @Test func aSourceIsTheIDOfACallOrTheNameOfItsTool() {
        let fetched = step("Rooms: 412 EUR")
        #expect(RichSource.check(figures("€412", source: "call_1"), against: [fetched]) == .proven(fetched))
        #expect(RichSource.check(figures("€412", source: "web_fetch"), against: [step("€7", id: "call_0"), fetched]) == .proven(fetched))
        #expect(RichSource.check(figures("€412", source: "web_search"), against: [fetched]) == .wrong)
        #expect(RichSource.check(figures("€412", source: "web_fetch"), against: []) == .wrong)
    }

    @Test func aSubagentsCallCounts() {
        let fetched = step("€412")
        var parent = step("Done.", id: "call_9", name: "subagent")
        parent.children = [fetched]
        #expect(RichSource.check(figures("€412", source: "web_fetch"), against: [parent]) == .proven(fetched))
    }

    @Test func oneNumberThatIsNotThereMakesTheCardText() {
        let table = RichCard(title: nil, source: "web_fetch", content: .table(RichCard.Cells(
            columns: ["Train", "From"], rows: [["Fast", "€26"], ["Slow", "€20"]])))
        #expect(RichSource.check(table, against: [step("Fast €26, slow €21")]) == .wrong)
        #expect(RichSource.check(table, against: [step("€26", id: "a"), step("€20", id: "b")]) == .wrong, "they must be in one answer")
        #expect(RichSource.check(figures("€412", source: "web_fetch", title: "Under €500"), against: [step("€412")]) == .wrong)
    }

    @Test func anAnswerThatFailedProvesNothing() {
        #expect(RichSource.check(figures("404", source: "web_fetch"), against: [step("Error 404", isError: true)]) == .wrong)
        var running = step("")
        running.result = nil
        #expect(RichSource.check(figures("4", source: "web_fetch"), against: [running]) == .wrong)
    }

    @Test func aCardWithNoNumberIsNotCalledSourced() {
        #expect(RichSource.check(figures("Sunny", source: "web_fetch"), against: [step("Sunny")]) == .unnamed)
    }

    @Test(arguments: [
        ("2.0", "2"), ("1,234", "1234"), ("1.234,5", "1234.5"), ("1,234.50", "1234.5"), ("1,234,567", "1234567"), ("0,5", "0.5"),
        ("2 h 50 min", "50 or 2"), ("9:30", "at 09:30"), ("14 May", "2026-05-14"), ("12.05.2026", "12, 5 and 2026"), ("−7°", "-7"),
        ("€1.234", "1234"), ("€1.234", "1.234"),
    ])
    func theSameNumberIsFoundHoweverItIsWritten(shown: String, found: String) {
        #expect(RichSource.check(figures(shown, source: "web_fetch"), against: [step(found)]) != .wrong)
    }

    @Test(arguments: [("7", "-7"), ("-7", "7"), ("21", "0.21"), ("1.2", "12"), ("1.23", "123"), ("4", "412"), ("1.7", "1.71"), ("12", "1.2")])
    func aNumberThatOnlyLooksAlikeIsNotTheSame(shown: String, found: String) {
        #expect(RichSource.check(figures(shown, source: "web_fetch"), against: [step(found)]) == .wrong)
    }

    @Test func aChartIsCheckedByItsValuesAndLabels() {
        let chart = RichCard(title: nil, source: "web_fetch", content: .chart(RichCard.Graph(style: .bar, points: [
            RichCard.Graph.Point(label: "2021", value: 1.7), RichCard.Graph.Point(label: "2022", value: -2),
        ])))
        #expect(RichSource.check(chart, against: [step("2021: 1.7, 2022: -2.0")]) != .wrong)
        #expect(RichSource.check(chart, against: [step("2021: 1.7, 2023: -2.0")]) == .wrong)
    }

    @Test func aDigestShowsOnlyPagesTheReplyFound() throws {
        let search = step("""
            Title: Tram 28
            URL: https://news.example/tram
            Highlights:
            New cars.
            Title: Tiles
            URL: https://art.example/t
            """, name: "web_search")
        let picked = RichCard.Article(title: "BUY NOW", link: "https://news.example/tram")
        let found = try #require(RichSource.articles([picked], in: [search]))
        #expect(found.map(\.title) == ["Tram 28"], "the title is the one of the site, not of the model")
        #expect(RichSource.articles([picked, RichCard.Article(link: "https://news.example/other")], in: [search]) == nil)
        #expect(RichSource.articles([RichCard.Article(link: "javascript:alert(1)")], in: [search]) == nil)
        #expect(RichSource.articles([picked], in: []) == nil)
    }

    @Test func theSourceLineNamesTheSitesAndNeverTheModelsWords() {
        let results = (1...3).map { "Title: Page \($0)\nURL: https://site\($0).example/a\nHighlights:\n\($0)" }.joined(separator: "\n\n")
        #expect(RichSource.line(for: step(results, name: "web_search"), at: nil) == "site1.example, site2.example, 1 more")
        #expect(RichSource.line(for: step("1", name: "price_list"), at: nil) == "Price list")
    }
}

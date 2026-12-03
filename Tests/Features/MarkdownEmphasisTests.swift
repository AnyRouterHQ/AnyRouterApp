import Foundation
import Testing
@testable import AnyRouter

/// Bold that CommonMark refuses next to punctuation (curly quotes, colons) used to show literal asterisks.
struct MarkdownEmphasisTests {
    private func plain(_ markdown: String) -> String { ReplyAttributedText.make(markdown).string }

    @Test func boldAroundCurlyQuotesAfterASpaceIsUntouched() {
        let text = "the custom **“tình nguyện”** (voluntary)"
        #expect(MarkdownEmphasis.repair(text) == text)
    }

    @Test func boldGluedToAWordBeforeACurlyQuoteMovesPastTheQuote() {
        #expect(MarkdownEmphasis.repair("lễ**“tình nguyện”** (voluntary celebration)") == "lễ“**tình nguyện”** (voluntary celebration)")
        #expect(!plain("lễ**“tình nguyện”** (voluntary celebration)").contains("*"))
    }

    @Test func boldClosingAfterAColonAndBeforeAWordMovesBeforeTheColon() {
        #expect(MarkdownEmphasis.repair("- **Tên:**Giá") == "- **Tên**:Giá")
        #expect(plain("- **Tên:**Giá") == "•\tTên:Giá")
        #expect(!plain("**Why it’s true:** “Mừng”").contains("*"))
    }

    @Test func boldInsideListItemsRenders() {
        let text = "1. **Lễ“hội”**vui\n2. **Tết**: nghỉ\n- đoàn**“viên”**, ok"
        #expect(!plain(text).contains("*"))
    }

    @Test func anOpenBoldInAStreamingTailIsClosedSoItShowsBold() {
        #expect(MarkdownEmphasis.repair("Result: **Why it’s") == "Result: **Why it’s**")
        #expect(MarkdownEmphasis.repair("Result: **Why it’s  ") == "Result: **Why it’s**  ")
        #expect(MarkdownEmphasis.repair("Result: **bold*") == "Result: **bold**")
        #expect(!plain("Result: **Why it’s").contains("*"))
    }

    @Test func aLoneMarkerAtTheEndOfTheTextIsHiddenUntilItsWordsArrive() {
        #expect(MarkdownEmphasis.repair("Result: **") == "Result: ")
        #expect(MarkdownEmphasis.repair("Result:\n\n**") == "Result:\n\n")
    }

    @Test func codeSpansAndFencesAreLeftAlone() {
        let span = "use `**“a”**` here"
        #expect(MarkdownEmphasis.repair(span) == span)
        let fence = "```\nlet x = a**“b”**\n```"
        #expect(MarkdownEmphasis.repair(fence) == fence)
    }

    @Test func spacedStarsAndPairedBoldAreLeftAlone() {
        for text in ["2 ** 3 ** 4", "**one** and **two**", "a **b**, c **d**."] { #expect(MarkdownEmphasis.repair(text) == text) }
    }
}

import Foundation
import Testing
@testable import AnyRouter

/// Where the formulas of a page are, and how they reach the page view. A formula that is missed shows as raw LaTeX and
/// text that is taken for one loses its words, so both sides are pinned here.
struct PaperMathLogicTests {
    private func spans(_ markdown: String) -> [PaperSpan] { PaperMathLogic.spans(markdown) }

    // MARK: Formulas

    @Test func dollarsMarkAFormulaInALineAndDoubleDollarsOneOnItsOwn() {
        #expect(spans(#"Area $\pi r^2$ here"#) == [.text("Area "), .inline(#"\pi r^2"#), .text(" here")])
        #expect(spans("$$\na = b\n$$") == [.block("a = b")])
        #expect(spans("$x$") == [.inline("x")])
        #expect(spans("plain words") == [.text("plain words")])
        #expect(spans("").isEmpty)
    }

    /// Models write these in spite of the prompt, so they are read the same way.
    @Test func parenthesesAndBracketsWithBackslashesAreFormulasToo() {
        #expect(spans(#"so \(a+b\) and \[c = d\]"#) == [.text("so "), .inline("a+b"), .text(" and "), .block("c = d")])
        #expect(spans(#"open \(a"#) == [.text(#"open \(a"#)], "no closing mark: it stays text")
        #expect(spans(#"open \[a"#) == [.text(#"open \[a"#)])
    }

    /// The usual rule: no space after the opening dollar or before the closing one, no digit after it, one line.
    @Test func moneyStaysText() {
        #expect(spans("$5 and $10") == [.text("$5 and $10")])
        #expect(spans("it costs $5") == [.text("it costs $5")])
        #expect(spans("a $ b$ c") == [.text("a $ b$ c")])
        #expect(spans("$a$1") == [.text("$a$1")])
        #expect(spans("$a\nb$") == [.text("$a\nb$")])
        #expect(spans("end $") == [.text("end $")])
    }

    @Test func anEscapedDollarIsNotAFormulaAndOneInsideAFormulaDoesNotCloseIt() {
        #expect(spans(#"\$5 and \$6"#) == [.text(#"\$5 and \$6"#)])
        #expect(spans(#"$a\$b$"#) == [.inline(#"a\$b"#)])
        #expect(spans(#"tail\"#) == [.text(#"tail\"#)], "a backslash at the very end is kept")
        #expect(spans(#"a\*b"#) == [.text(#"a\*b"#)])
    }

    @Test func emptyFormulasStayText() {
        #expect(spans("$$$$") == [.text("$$$$")])
        #expect(spans("$$ $$") == [.text("$$ $$")])
        #expect(spans("$$ open") == [.text("$$ open")])
        #expect(spans(#"\(\)"#) == [.text(#"\(\)"#)])
    }

    // MARK: Code

    @Test func codeSpansKeepTheirDollars() {
        #expect(spans("use `$x$` then $y$") == [.text("use `$x$` then "), .inline("y")])
        #expect(spans("``a ` $b$`` c") == [.text("``a ` $b$`` c")], "a longer run closes only on a run as long")
        #expect(spans("`open $x$") == [.text("`open "), .inline("x")], "a backtick that never closes is only a backtick")
    }

    @Test func codeBlocksKeepTheirDollars() {
        let fenced = "```\n$x$\n```\n$y$"
        #expect(spans(fenced) == [.text("```\n$x$\n```\n"), .inline("y")])
        #expect(spans("~~~\n$x$\n~~~") == [.text("~~~\n$x$\n~~~")])
        #expect(spans("  ```swift\n$x$") == [.text("  ```swift\n$x$")], "a block that never closes runs to the end")
        let nested = "````\n```\n~~~\n$x$\n````\n$y$"
        #expect(spans(nested).last == .inline("y"), "a shorter fence or another mark does not close the block")
        #expect(spans(nested).count == 2)
    }

    @Test func fourSpacesOrTwoBackticksDoNotOpenABlock() {
        #expect(spans("    ```\n$x$") == [.text("    ```\n"), .inline("x")])
        #expect(spans("`` $x$") == [.text("`` "), .inline("x")])
        #expect(spans("   ") == [.text("   ")])
    }

    // MARK: What the model's answer becomes

    @Test func everyFormulaIsWrittenWithDollars() {
        #expect(PaperMathLogic.canonical(#"so \(a\) and \[ b \] and $c$ and $$d$$ and $5"#) == "so $a$ and $$b$$ and $c$ and $$d$$ and $5")
        let once = PaperMathLogic.canonical("# T\n\n$$\nx\n$$\n")
        #expect(once == "# T\n\n$$x$$\n")
        #expect(PaperMathLogic.canonical(once) == once)
    }

    // MARK: What the page view gets

    @Test func aFormulaBecomesAnImageLinkThatCarriesItsLatex() throws {
        #expect(PaperMathLogic.renderable("a $x$ b") == "a ![Formula](armath://i/eA) b")
        #expect(PaperMathLogic.link("x", isBlock: true) == "![Formula](armath://b/eA)")
        for latex in [#"\frac{a}{b}"#, ">>>?", "???", "x_1 + [y]", "đạo hàm"] {
            for isBlock in [true, false] {
                let link = PaperMathLogic.link(latex, isBlock: isBlock)
                let address = try #require(link.dropFirst("![Formula](".count).dropLast().description.removingPercentEncoding)
                #expect(!address.contains("+") && !address.dropFirst("armath://".count + 2).contains("/") && !address.contains("="))
                #expect(PaperMathLogic.formula(from: URL(string: address)) == PaperFormula(latex: latex, isBlock: isBlock))
            }
        }
    }

    @Test func aFormulaAloneOnItsLineIsItsOwnParagraph() {
        #expect(PaperMathLogic.renderable("Text\n$$x$$\nmore") == "Text\n\n\n![Formula](armath://b/eA)\n\n\nmore")
        #expect(PaperMathLogic.renderable("$$x$$") == "\n\n![Formula](armath://b/eA)\n\n")
        #expect(PaperMathLogic.renderable("a\n  $$x$$") == "a\n  \n\n![Formula](armath://b/eA)\n\n")
        #expect(PaperMathLogic.renderable("1. $$x$$") == "1. ![Formula](armath://b/eA)", "inside a line it stays in the line")
    }

    @Test func otherLinksAreNotFormulas() {
        #expect(PaperMathLogic.formula(from: nil) == nil)
        #expect(PaperMathLogic.formula(from: URL(string: "https://example.com/i/eA")) == nil)
        #expect(PaperMathLogic.formula(from: URL(string: "armath://x/eA")) == nil)
        #expect(PaperMathLogic.formula(from: URL(string: "armath://i/")) == nil)
        #expect(PaperMathLogic.formula(from: URL(string: "armath://i/e")) == nil, "not base64")
        #expect(PaperMathLogic.formula(from: URL(string: "armath://i/_w")) == nil, "not text")
    }
}

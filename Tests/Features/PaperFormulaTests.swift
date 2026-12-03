import Foundation
import SwiftUI
import Testing
import UIKit
@testable import AnyRouter

/// The typesetter behind the page view. These run SwiftMath for real, so they also show its fonts are in the bundle.
struct PaperFormulaTests {
    @Test func aFormulaIsTypesetAndADisplayFormulaIsTaller() throws {
        let inline = try #require(PaperMathImage.render(#"\frac{a}{b}"#, display: false, size: 17))
        let display = try #require(PaperMathImage.render(#"\frac{a}{b}"#, display: true, size: 17))
        #expect(inline.size.width > 0 && inline.size.height > 0)
        #expect(display.size.height > inline.size.height)
        let large = try #require(PaperMathImage.render("x^2", display: false, size: 34))
        let small = try #require(PaperMathImage.render("x^2", display: false, size: 17))
        #expect(large.size.width > small.size.width, "formulas follow the text size")
    }

    @Test func theDemoPagesFormulasAreAllTypeset() {
        let formulas = PaperMathLogic.spans(PaperDemoPage.reply).compactMap { span -> String? in
            switch span {
            case .inline(let latex), .block(let latex): latex
            case .text: nil
            }
        }
        #expect(formulas.count == 4)
        for latex in formulas {
            #expect(PaperMathImage.render(latex, display: true, size: 17) != nil, "\(latex)")
        }
    }

    @Test func latexThatCannotBeTypesetIsShownAsItsSource() {
        #expect(PaperMathImage.render(#"\frac{a"#, display: true, size: 17) == nil)
        #expect(PaperMathImage.render(#"\notacommand{x}"#, display: false, size: 17) == nil)
        let source = PaperMathImage.source(#"\frac{a"#, size: 17)
        #expect(source.size.width > 10 && source.size.height > 5)
        #expect(PaperMathImage.source("", size: 17).size.width >= 1)
    }

    @MainActor @Test func aFormulaWithAPartUnderTheLineHasADescent() {
        #expect(PaperMathImage.descent(#"\frac{a}{b}"#, size: 17) > 0)
        #expect(PaperMathImage.descent(#"\frac{a"#, size: 17) == 0, "no formula, no descent")
    }

    @Test func theInlineProviderDrawsFormulasAndLoadsNothingElse() async throws {
        let provider = PaperInlineFormulaProvider(size: 17)
        let formula = try #require(URL(string: "armath://i/eA"))
        _ = try await provider.image(with: formula, label: "Formula")
        let broken = try #require(URL(string: PaperMathLogic.link(#"\frac{a"#, isBlock: false).dropFirst("![Formula](".count).dropLast().description))
        _ = try await provider.image(with: broken, label: "Formula")
        let remote = try #require(URL(string: "https://example.com/pixel.png"))
        await #expect(throws: BlockedInlineImageProvider.Blocked.self) {
            _ = try await provider.image(with: remote, label: "x")
        }
    }
}

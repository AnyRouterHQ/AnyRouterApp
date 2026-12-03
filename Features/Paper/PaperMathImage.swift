import SwiftMath
import UIKit

/// SwiftMath behind three calls. It typesets LaTeX with Core Text into a picture; no web view and no script.
/// The pictures are black on clear and are shown as templates, so a formula takes the color of the text around it.
enum PaperMathImage {
    /// The formula at the text size `size`, or nil when SwiftMath cannot parse it.
    static func render(_ latex: String, display: Bool, size: CGFloat) -> UIImage? {
        let math = MTMathImage(latex: latex, fontSize: size, textColor: .black, labelMode: display ? .display : .text)
        return math.asImage().1
    }

    /// The LaTeX itself in a fixed-width font, for a formula that cannot be typeset. Nothing of the page is dropped.
    static func source(_ latex: String, size: CGFloat) -> UIImage {
        let text = NSAttributedString(string: latex, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular), .foregroundColor: UIColor.black,
        ])
        let bounds = text.size()
        let canvas = CGSize(width: max(ceil(bounds.width), 1), height: max(ceil(bounds.height), 1))
        return UIGraphicsImageRenderer(size: canvas).image { _ in text.draw(at: .zero) }
    }

    /// How far a formula in a line reaches under its baseline, so it can sit on the line of the text around it.
    /// SwiftMath gives the measure only through its label, which is laid out here and never shown.
    @MainActor static func descent(_ latex: String, size: CGFloat) -> CGFloat {
        let label = MTMathUILabel()
        label.labelMode = .text
        label.fontSize = size
        label.latex = latex
        label.layoutIfNeeded()
        return label.displayList?.descent ?? 0
    }
}

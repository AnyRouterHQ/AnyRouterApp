import UIKit

/// Demo data for screenshots and UI tests (`-ARDemoData YES`). The Simulator has no camera, so Scan Page gives this
/// sample page, and the reader's answer is canned: no engine and no network are involved.
enum PaperDemoPage {
    static let name = "Sample page"

    static let reply = ##"""
        # Gaussian integral

        The area under the bell curve is $\sqrt{\pi}$:

        $$\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}$$

        | n | n! |
        | --- | --- |
        | 3 | 6 |
        | 4 | 24 |

        - Euler: $e^{i\pi} + 1 = 0$
        - Pythagoras: $a^2 + b^2 = c^2$
        """##

    /// A page of notes drawn in black on white, as a PNG.
    static func image() -> Data {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let lines = ["Gaussian integral", "The area under the bell curve", "n      n!", "3      6", "4      24"]
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (row, line) in lines.enumerated() {
                let font = UIFont.systemFont(ofSize: row == 0 ? 56 : 36)
                line.draw(at: CGPoint(x: 70, y: 90 + CGFloat(row) * 90), withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
        }
    }
}

/// The demo's reader on this device: it answers with the sample page whatever the photo shows.
struct PaperDemoReader: ImageTextReading {
    func read(_ image: Data) async throws -> ImageText {
        ImageText(text: PaperDemoPage.reply)
    }
}

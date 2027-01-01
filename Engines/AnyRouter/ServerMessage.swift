import Foundation

/// AnyRouter's refusals can end with where to buy credit. The app shows no purchase link (App Review 3.1.1, D37),
/// so those sentences are left out before a message reaches the screen.
enum ServerMessage {
    static let fallback = "AnyRouter refused this request. Choose another model."
    private static let purchase = ["/dashboard/credits", "anyrouter.dev/pricing", "purchase", "add credit", "top up"]

    static func withoutPurchaseSteps(_ message: String) -> String {
        guard isPurchase(message) else { return message }
        let kept = message.replacingOccurrences(of: "(?<=[.!?])\\s+", with: "\n", options: .regularExpression)
            .split(separator: "\n")
            .filter { !isPurchase(String($0)) }
            .joined(separator: " ")
        return kept.isEmpty ? fallback : kept
    }

    private static func isPurchase(_ text: String) -> Bool {
        let text = text.lowercased()
        return purchase.contains { text.contains($0) }
    }
}

import Foundation

/// How a cloud model is billed. `byok` means the user pays the provider with their own key.
enum CloudBilling: String, Codable, Sendable { case free, credits, byok, unknown }

enum CloudAvailability: String, Codable, Sendable { case usable, needsKey, noRoute, disabled }

/// Prices in USD per 1M tokens. `nil` means the catalog did not say.
struct CloudPricing: Hashable, Codable, Sendable {
    var input: Decimal?
    var output: Decimal?
    var cacheRead: Decimal?
    var billing: CloudBilling

    var isFree: Bool {
        billing == .free || (input == 0 && output == 0)
    }
}

struct CloudInfo: Hashable, Codable, Sendable {
    var pricing: CloudPricing
    var availability: CloudAvailability
    var upstreamCount: Int?
    var memberCount: Int?
    var supportsVision: Bool
    var supportsReasoning: Bool
    var created: Date?
    var logoURL: URL?
    var providerName: String? = nil
    var knowledgeCutoff: String? = nil
    /// Upstream providers that can serve it, by catalog name. Optional so a saved list from an older build still decodes.
    var upstreamNames: [String]? = nil
    var maxOutputTokens: Int? = nil
    /// The `reasoning_effort` that the Thinking switch asks for. Nil when the switch would not change how the model answers.
    var thinkingEffort: String? = nil
}

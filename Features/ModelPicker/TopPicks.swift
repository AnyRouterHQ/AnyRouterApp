import Foundation

struct TopPicksConfig: Codable, Equatable, Sendable {
    var fallback: [String]
    var usageCount: Int

    static let standard = TopPicksConfig(
        fallback: ["anthropic/claude-sonnet-4-6", "openai/gpt-5", "google/gemini-2.5-pro"],
        usageCount: 3)

    static func bundled(_ bundle: Bundle = .main) -> TopPicksConfig {
        guard let url = bundle.url(forResource: "top-picks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(TopPicksConfig.self, from: data) else { return .standard }
        return config
    }
}

enum TopPicks {
    static func compose(
        config: TopPicksConfig, models: [ModelDescriptor], usageRank: [String: Int]
    ) -> [ModelDescriptor] {
        let usable = models.filter { $0.source == .anyrouter && $0.isInstalled }
        let byWire = Dictionary(usable.map { ($0.wireID, $0) }, uniquingKeysWith: { first, _ in first })
        let ranked = usable
            .filter { usageRank[$0.wireID] != nil }
            .sorted { (usageRank[$0.wireID] ?? 0) < (usageRank[$1.wireID] ?? 0) }
        return ranked.isEmpty ? config.fallback.compactMap { byWire[$0] } : Array(ranked.prefix(config.usageCount))
    }
}

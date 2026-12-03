import Foundation

struct ModelUsage: Codable, Equatable, Sendable {
    var id: String
    var rank: Int
    var tokens: Int
    var requests: Int

    var summary: String {
        if tokens > 0 { return "\(PriceFormat.compactCount(tokens)) \(tokens == 1 ? "token" : "tokens")" }
        return "\(PriceFormat.compactCount(requests)) \(requests == 1 ? "request" : "requests")"
    }

    var weeklySummary: String { summary + " this week" }
}

protocol WeeklyUsageSource: Sendable {
    func fetchWeeklyUsage() async throws -> [ModelUsage]
}

struct WeeklyUsageCache {
    static let maxAge: TimeInterval = 6 * 3600
    private static let dataKey = "models.weeklyUsage.v1"
    private static let dateKey = "models.weeklyUsage.fetchedAt"

    let defaults: UserDefaults

    func load() -> [ModelUsage] {
        guard let data = defaults.data(forKey: Self.dataKey),
              let usage = try? JSONDecoder().decode([ModelUsage].self, from: data) else { return [] }
        return usage
    }

    func isFresh(now: Date) -> Bool {
        guard let date = defaults.object(forKey: Self.dateKey) as? Date, !load().isEmpty else { return false }
        return now.timeIntervalSince(date) < Self.maxAge
    }

    func save(_ usage: [ModelUsage], at date: Date) {
        if let data = try? JSONEncoder().encode(usage) { defaults.set(data, forKey: Self.dataKey) }
        defaults.set(date, forKey: Self.dateKey)
    }
}

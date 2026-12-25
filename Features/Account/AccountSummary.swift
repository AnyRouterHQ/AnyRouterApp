import Foundation

/// What the account card shows. Built once from the three AnyRouter endpoints so views never touch JSON.
/// Codable for the launch cache: it holds no token, only what the card shows.
struct AccountSummary: Equatable, Codable, Sendable {
    struct Credits: Equatable, Codable, Sendable {
        var balance: Double
        var used: Double?
    }

    struct FreeRequests: Equatable, Codable, Sendable {
        var remaining: Int
        var limit: Int
    }

    struct KeyUsage: Equatable, Codable, Sendable {
        var label: String?
        var limit: Double?
        var limitRemaining: Double?
        var usage: Double?
    }

    var displayName: String?
    var email: String?
    var avatarURL: URL?
    var plan: String?
    /// `email_verified` from /me. Nil when the server does not say, which counts as verified.
    var emailVerified: Bool?
    var credits: Credits?
    var freeRequests: FreeRequests?
    var keyUsage: KeyUsage?

    var isEmpty: Bool {
        displayName == nil && email == nil && avatarURL == nil && plan == nil
            && credits == nil && freeRequests == nil && keyUsage == nil
    }

    /// The server says the email is not verified yet. Chat keeps working; Settings asks once, quietly.
    var needsEmailVerification: Bool { emailVerified == false }

    var title: String { displayName ?? email ?? "AnyRouter account" }

    var initials: String {
        let source = displayName ?? email?.split(separator: "@").first.map(String.init) ?? ""
        let letters = source.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2).compactMap(\.first)
        return letters.isEmpty ? "A" : String(letters).uppercased()
    }

    var usageLine: String? {
        if let credits { return "Credits: \(Self.money(credits.balance))" }
        if let freeRequests { return "\(freeRequests.remaining) of \(freeRequests.limit) free requests left" }
        if let key = keyUsage {
            if let remaining = key.limitRemaining, let limit = key.limit {
                return "Key: \(Self.money(remaining)) of \(Self.money(limit)) left"
            }
            if let usage = key.usage { return "Key usage: \(Self.money(usage))" }
        }
        return nil
    }

    struct Fact: Equatable, Identifiable, Sendable {
        var title: String
        var value: String
        var id: String { title }
    }

    /// The rows of the account page: only what the server said.
    var facts: [Fact] {
        var rows: [Fact] = []
        if let credits {
            rows.append(Fact(title: "Credits", value: Self.money(credits.balance)))
            if let used = credits.used { rows.append(Fact(title: "Credits Used", value: Self.money(used))) }
        }
        if let freeRequests {
            rows.append(Fact(title: "Free Requests Left", value: "\(freeRequests.remaining) of \(freeRequests.limit)"))
        }
        if let key = keyUsage, let remaining = key.limitRemaining, let limit = key.limit {
            rows.append(Fact(title: "Key Limit Left", value: "\(Self.money(remaining)) of \(Self.money(limit))"))
        }
        if let plan { rows.append(Fact(title: "Plan", value: plan)) }
        return rows
    }

    /// Nil when the email is already the title.
    var emailLine: String? { email == title ? nil : email }

    var subtitle: String? {
        let line = [usageLine, plan.map { "\($0) plan" }].compactMap { $0 }.joined(separator: " · ")
        let lines = [emailLine, line.isEmpty ? nil : line].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(2)))
    }

    static func parse(me: Data?, credits: Data?, key: Data?) -> AccountSummary {
        var summary = AccountSummary()
        if let profile = object(me) {
            summary.displayName = string(profile, ["name", "display_name", "displayName", "username"])
            summary.email = string(profile, ["email"])
            summary.avatarURL = string(profile, ["image_url", "avatar_url", "avatarUrl", "image", "picture", "avatar"])
                .flatMap(URL.init(string:))
                .flatMap { $0.scheme == "https" ? $0 : nil }
            summary.plan = planName(profile)
            summary.emailVerified = profile["email_verified"] as? Bool
            // Sign-in keys get 403 on /credits, so /me's balance is the usual source.
            if let balance = number(profile, ["balance"]) { summary.credits = Credits(balance: balance, used: nil) }
        }
        if let credits = object(credits) {
            if let balance = number(credits, ["balance"]) {
                summary.credits = Credits(balance: balance, used: number(credits, ["used"]))
            }
            if let free = credits["free_requests"] as? [String: Any],
               let remaining = number(free, ["remaining"]), let limit = number(free, ["limit"]) {
                // Counts come from the server: clamp them so an absurd number cannot trap the conversion.
                summary.freeRequests = FreeRequests(remaining: Int(min(max(remaining, 0), 1e9)), limit: Int(min(max(limit, 0), 1e9)))
            }
        }
        if let key = object(key) {
            let usage = KeyUsage(
                label: string(key, ["label"]),
                limit: number(key, ["limit"]),
                limitRemaining: number(key, ["limit_remaining"]),
                usage: number(key, ["usage", "real_usage"])
            )
            if usage != KeyUsage() { summary.keyUsage = usage }
        }
        return summary
    }

    private static func object(_ data: Data?) -> [String: Any]? {
        guard let data, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (root["data"] as? [String: Any]) ?? root
    }

    private static func string(_ dict: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let text = (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { return text }
        }
        return nil
    }

    private static func number(_ dict: [String: Any], _ keys: [String]) -> Double? {
        for key in keys {
            if let value = dict[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() { return value.doubleValue }
        }
        return nil
    }

    private static func planName(_ dict: [String: Any]) -> String? {
        for key in ["plan", "plan_name", "tier"] {
            if let text = dict[key] as? String, !text.isEmpty { return text.capitalized }
            if let nested = dict[key] as? [String: Any], let text = string(nested, ["name", "id", "slug"]) { return text.capitalized }
        }
        return nil
    }
}

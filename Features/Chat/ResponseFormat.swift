import Foundation

enum ResponseFormat {
    static func seconds(_ ms: Int) -> String {
        if ms < 100 { return "<0.1s" }
        if ms >= 10_000 { return "\(Int((Double(ms) / 1000).rounded()))s" }
        return String(format: "%.1fs", Double(ms) / 1000)
    }

    static func speed(_ tokensPerSecond: Double) -> String {
        "\(Int(tokensPerSecond.rounded())) tok/s"
    }

    static func size(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }

    static func title(requestedName: String?, requestedID: String?, metadata: ResponseMetadata?) -> String? {
        let served = metadata?.servedModelName
        guard let requestedName else { return served }
        guard let served, served != requestedName else { return requestedName }
        let routed = requestedID?.hasPrefix("anyrouter/anyrouter/") == true
        return routed ? "\(requestedName) → \(served)" : served
    }

    static func prettyName(_ id: String) -> String {
        let bare = id.split(separator: "/").last.map(String.init) ?? id
        return bare.split(separator: "-").map { token -> String in
            let text = String(token)
            let hasDigit = text.contains { $0.isNumber }
            let hasLetter = text.contains { $0.isLetter }
            if hasDigit && hasLetter && text.count <= 4 { return text.uppercased() }
            return text.prefix(1).uppercased() + text.dropFirst()
        }.joined(separator: " ")
    }
}

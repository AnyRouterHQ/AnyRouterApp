import Foundation

extension ModelDescriptor {
    static let autoRouterID = "anyrouter/anyrouter/auto"
    /// Needs the user's own provider keys, so it is not offered by default.
    static let byokRouterID = "anyrouter/anyrouter/byok"

    var wireID: String {
        source == .anyrouter && id.hasPrefix("anyrouter/") ? String(id.dropFirst("anyrouter/".count)) : id
    }

    var cloudProvider: String? {
        guard source == .anyrouter, let slash = wireID.firstIndex(of: "/") else { return nil }
        return String(wireID[..<slash])
    }

    var isRouter: Bool { cloudProvider == "anyrouter" }

    var shortName: String { ModelShortLabel.name(of: self) }
}

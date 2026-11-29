import Foundation

/// Links to AnyRouter artifacts inside the app: `https://anyrouter.dev/a/<id>` opens in the artifact viewer.
enum ArtifactLinkLogic {
    /// The artifact id of a link, or nil for any other address.
    static func id(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", ["anyrouter.dev", "www.anyrouter.dev"].contains(url.host()?.lowercased()) else { return nil }
        let parts = url.path(percentEncoded: false).split(separator: "/")
        guard parts.count == 2, parts[0] == "a", parts[1].count <= 64,
              parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return String(parts[1])
    }

    /// The file name a downloaded entry of someone else's artifact is shown as, read from its first bytes: a page or an SVG.
    /// Nil for anything else, which then opens in Safari.
    static func entryName(sniffing data: Data) -> String? {
        let head = String(decoding: data.prefix(1024), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if head.hasPrefix("<svg") || (head.hasPrefix("<?xml") && head.contains("<svg")) { return "index.svg" }
        if head.hasPrefix("<!doctype html") || head.hasPrefix("<html") { return "index.html" }
        return nil
    }
}

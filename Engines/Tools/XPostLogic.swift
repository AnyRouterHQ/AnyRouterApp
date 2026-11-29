import Foundation

/// Reads an x.com or twitter.com post through the official oEmbed endpoint. The post pages need JavaScript, so the
/// plain page fetch returns no text. Only the numeric post id leaves the device, to the `publish.x.com` host.
enum XPostLogic {
    enum Route: Equatable {
        case notX
        case post(oEmbed: URL)
        case needsBrowser
    }

    static let needsBrowserMessage = "This x.com page needs a browser to load. Only single post links (x.com/<user>/status/<id>) can be read."
    static let unavailableMessage = "The post could not be loaded. It may be deleted or not public."

    private static let hosts: Set<String> = ["x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com"]

    static func route(for url: URL) -> Route {
        guard let host = url.host()?.lowercased(), hosts.contains(host) else { return .notX }
        guard let id = statusID(in: url.pathComponents) else { return .needsBrowser }
        var components = URLComponents(string: "https://publish.x.com/oembed")
        components?.queryItems = [
            URLQueryItem(name: "url", value: "https://x.com/i/status/\(id)"),
            URLQueryItem(name: "omit_script", value: "1"),
        ]
        guard let oEmbed = components?.url else { return .needsBrowser }
        return .post(oEmbed: oEmbed)
    }

    /// `/<user>/status/<id>` and `/i/web/status/<id>`, with anything after the id (`/photo/1`) ignored.
    private static func statusID(in path: [String]) -> String? {
        let parts = path.filter { $0 != "/" }
        var rest = parts[...]
        guard rest.count >= 3 else { return nil }
        let user = rest.removeFirst()
        if user == "i", rest.first == "web" { rest.removeFirst() }
        guard rest.first == "status", rest.count >= 2 else { return nil }
        let id = rest[rest.startIndex + 1]
        guard !id.isEmpty, id.count <= 25, id.allSatisfy(\.isASCII), id.allSatisfy(\.isNumber) else { return nil }
        return id
    }

    private struct OEmbed: Decodable {
        let authorName: String?
        let authorURL: String?
        let html: String

        enum CodingKeys: String, CodingKey {
            case authorName = "author_name"
            case authorURL = "author_url"
            case html
        }
    }

    /// Plain text for a model from the oEmbed JSON, or nil when the body is not a post.
    static func text(fromOEmbed data: Data, source: String) -> String? {
        guard let embed = try? JSONDecoder().decode(OEmbed.self, from: data),
            let paragraph = firstMatch(paragraphPattern, in: embed.html)
        else { return nil }
        let body = HTMLText.readable(paragraph)
        guard !body.isEmpty else { return nil }
        let handle = embed.authorURL.flatMap { URL(string: $0)?.lastPathComponent }.map { "@" + $0 }
        let name = embed.authorName
        var author = [handle, name.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        if author.isEmpty { author = "unknown author" }
        let afterText = embed.html.components(separatedBy: "</p>").last ?? ""
        let date = lastMatch(anchorTextPattern, in: afterText).map { HTMLText.readable($0) }.flatMap { $0.isEmpty ? nil : $0 }
        var out = "Post by \(author)" + (date.map { ", \($0)" } ?? "") + ":\n\(body)"
        let links = hrefs(in: paragraph)
        if !links.isEmpty { out += "\nLinks: " + links.joined(separator: ", ") }
        return out + "\nSource: \(source)"
    }

    private static func hrefs(in html: String) -> [String] {
        var seen = Set<String>()
        return hrefPattern.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            Range(match.range(at: 1), in: html).map { HTMLText.decode(String(html[$0])) }
        }.filter { seen.insert($0).inserted }
    }

    private static let paragraphPattern = regex("<p\\b[^>]*>(.*?)</p>")
    private static let anchorTextPattern = regex("<a\\b[^>]*>(.*?)</a>")
    private static let hrefPattern = regex("<a\\b[^>]*?href=\"([^\"]+)\"")

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static func firstMatch(_ pattern: NSRegularExpression, in text: String) -> String? {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            .flatMap { Range($0.range(at: 1), in: text) }.map { String(text[$0]) }
    }

    private static func lastMatch(_ pattern: NSRegularExpression, in text: String) -> String? {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).last
            .flatMap { Range($0.range(at: 1), in: text) }.map { String(text[$0]) }
    }
}

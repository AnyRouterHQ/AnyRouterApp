import Foundation
import Testing

@testable import AnyRouter

struct XPostLogicTests {
    private func route(_ text: String) -> XPostLogic.Route { XPostLogic.route(for: URL(string: text)!) }

    private func oEmbedID(_ text: String) -> String? {
        guard case .post(let url) = route(text), let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        precondition(url.host() == "publish.x.com", "only the official oEmbed host may be called")
        return items.first { $0.name == "url" }?.value
    }

    @Test func statusLinksOnEveryXHostAreReadThroughOEmbed() {
        for host in ["x.com", "www.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com", "X.COM"] {
            #expect(oEmbedID("https://\(host)/jack/status/20") == "https://x.com/i/status/20", "\(host)")
        }
    }

    @Test func iWebStatusQueryStringsAndTrailingPathsAreAccepted() {
        #expect(oEmbedID("https://x.com/i/web/status/1519480761749016577") == "https://x.com/i/status/1519480761749016577")
        #expect(oEmbedID("https://x.com/jack/status/20?s=46&t=abc") == "https://x.com/i/status/20")
        #expect(oEmbedID("https://x.com/jack/status/20/photo/1") == "https://x.com/i/status/20")
    }

    @Test func onlyThePostIdLeavesTheDevice() {
        guard case .post(let url) = route("https://x.com/someone/status/20?s=46&secret=1") else {
            Issue.record("not a post")
            return
        }
        let sent = url.absoluteString
        #expect(!sent.contains("someone"))
        #expect(!sent.contains("secret"))
        #expect(!sent.contains("s=46"))
    }

    @Test func otherXPagesNeedABrowser() {
        for url in ["https://x.com/", "https://x.com/jack", "https://x.com/home", "https://x.com/jack/status/", "https://x.com/jack/status/abc",
            "https://x.com/jack/with_replies", "https://twitter.com/search?q=a", "https://x.com/i/article/20"] {
            #expect(route(url) == .needsBrowser, "\(url)")
        }
    }

    @Test func otherHostsAreLeftAlone() {
        for url in ["https://example.com/jack/status/20", "https://notx.com/jack/status/20", "https://x.com.evil.org/jack/status/20", "https://t.co/abc"] {
            #expect(route(url) == .notX, "\(url)")
        }
    }

    @Test func theGuardStillSeesTheXHostOfTheOriginalURL() throws {
        let arguments = try #require(JSONValue.parse(##"{"url":"https://x.com/jack/status/20"}"##))
        let rules = ExfiltrationGuard(userTexts: ["hello"])
        #expect(rules.unsuppliedURLs(in: arguments) == ["https://x.com/jack/status/20"])
        #expect(ExfiltrationGuard(userTexts: ["see https://x.com/jack/status/20"]).unsuppliedURLs(in: arguments).isEmpty)
    }

    @Test func oEmbedJSONBecomesShortPlainText() throws {
        let json = ##"{"url":"https://x.com/jack/status/20","author_name":"jack","author_url":"https://x.com/jack","html":"<blockquote class=\"twitter-tweet\"><p lang=\"en\" dir=\"ltr\">Fish &amp; chips<br>on Friday <a href=\"https://t.co/abc123\">pic.twitter.com/abc123</a></p>&mdash; jack (@jack) <a href=\"https://x.com/jack/status/20?ref_src=twsrc%5Etfw\">March 21, 2006</a></blockquote>\n","type":"rich"}"##
        let text = try #require(XPostLogic.text(fromOEmbed: Data(json.utf8), source: "https://twitter.com/jack/status/20?s=1"))
        #expect(text == """
            Post by @jack (jack), March 21, 2006:
            Fish & chips
            on Friday pic.twitter.com/abc123
            Links: https://t.co/abc123
            Source: https://twitter.com/jack/status/20?s=1
            """)
    }

    @Test func aBodyThatIsNotAPostGivesNoText() {
        #expect(XPostLogic.text(fromOEmbed: Data("<html>error</html>".utf8), source: "https://x.com/a/status/1") == nil)
        #expect(XPostLogic.text(fromOEmbed: Data(##"{"html":"<blockquote></blockquote>"}"##.utf8), source: "s") == nil)
        #expect(XPostLogic.text(fromOEmbed: Data(##"{"html":"<blockquote><p></p></blockquote>"}"##.utf8), source: "s") == nil)
    }
}

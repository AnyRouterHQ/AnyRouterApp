import Foundation
import Testing
import WebKit
@testable import AnyRouter

/// The viewer's sandbox, below the UI tests (ArtifactSandboxTests): a page is served only its own artifact's files, every
/// file carries a policy with no web origin, and the page moves only on a link tap.
struct ArtifactViewerLogicTests {
    private let artifact = UUID(), other = UUID()

    @Test func pagesAndSVGsUseTheWebViewSVGsWithoutScriptsAndTheRestShowMarkdownOrSource() {
        #expect(ArtifactViewerLogic.renderer(for: .page) == .web(javaScript: true))
        #expect(ArtifactViewerLogic.renderer(for: .image) == .web(javaScript: false))
        for kind in [ArtifactKind.markdown, .document, .slides] { #expect(ArtifactViewerLogic.renderer(for: kind) == .markdown) }
        for kind in [ArtifactKind.diagram, .react, .sheet, .whiteboard, .design, .motion, .code] {
            #expect(ArtifactViewerLogic.renderer(for: kind) == .source)
        }
    }

    @Test func aFileURLNamesItsArtifactAsTheHostAndReadsBack() throws {
        let url = try #require(ArtifactViewerLogic.url(of: "css/site.css", in: artifact))
        #expect(url.absoluteString == "ar-artifact://\(artifact.uuidString.lowercased())/css/site.css")
        #expect(ArtifactViewerLogic.path(of: url, in: artifact) == "css/site.css")
    }

    @Test func anotherArtifactAnotherSchemeOrAClimbingPathIsNotServed() throws {
        let host = artifact.uuidString.lowercased(), otherHost = other.uuidString.lowercased()
        let refused = [
            "ar-artifact://\(otherHost)/secret.txt",
            "https://\(host)/index.html",
            "ar-artifact://\(host)/../\(otherHost)/secret.txt",
            "ar-artifact://\(host)/",
        ]
        for text in refused {
            let url = try #require(URL(string: text))
            #expect(ArtifactViewerLogic.path(of: url, in: artifact) == nil, "\(text)")
        }
    }

    @Test func eachFileGetsItsTypeTextAsUTF8() {
        let table = ["a.html": "text/html", "a.css": "text/css", "a.js": "text/javascript", "a.mjs": "text/javascript",
                     "a.json": "application/json", "a.svg": "image/svg+xml", "a.md": "text/markdown", "a.csv": "text/csv",
                     "a.py": "text/plain"]
        for (path, type) in table { #expect(ArtifactViewerLogic.mimeType(of: path) == type + "; charset=utf-8", "\(path)") }
        let binary = ["a.png": "image/png", "a.JPG": "image/jpeg", "a.jpeg": "image/jpeg", "a.gif": "image/gif", "a.webp": "image/webp",
                      "a.avif": "image/avif", "a.ico": "image/x-icon", "a.woff2": "font/woff2"]
        for (path, type) in binary { #expect(ArtifactViewerLogic.mimeType(of: path) == type, "\(path)") }
    }

    @Test func thePolicyAllowsOnlyTheArtifactsOwnOriginAndTheRulesBlockTheWeb() throws {
        let policy = ArtifactViewerLogic.contentSecurityPolicy(for: artifact)
        #expect(policy.hasPrefix("default-src 'self' ar-artifact://\(artifact.uuidString.lowercased()) "))
        #expect(!policy.contains("http") && !policy.contains("*") && policy.contains("form-action 'none'"))
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(ArtifactViewerLogic.contentRules.utf8)) as? [[String: [String: String]]])
        #expect(rules.map { $0["trigger"]?["url-filter"] } == ["^https?://", "^wss?://"])
        #expect(rules.allSatisfy { $0["action"]?["type"] == "block" })
    }

    @Test func thePageLoadsItsEntryOnceThenMovesOnlyOnATap() throws {
        let entry = try #require(ArtifactViewerLogic.url(of: "index.html", in: artifact))
        let next = try #require(ArtifactViewerLogic.url(of: "moved.html", in: artifact))
        let theirs = try #require(ArtifactViewerLogic.url(of: "secret.txt", in: other))
        let web = try #require(URL(string: "https://www.apple.com/"))
        func go(_ url: URL?, tap: Bool = false, main: Bool = true, first: Bool = false) -> ArtifactViewerLogic.Navigation {
            ArtifactViewerLogic.navigation(to: url, linkTap: tap, mainFrame: main, firstLoad: first, artifact: artifact)
        }
        #expect(go(entry, first: true) == .allow)
        #expect(go(web, first: true) == .cancel)
        #expect(go(next) == .cancel, "a script or a refresh cannot move the page")
        #expect(go(web) == .cancel)
        #expect(go(next, tap: true) == .allow, "a tapped link inside the artifact opens")
        #expect(go(web, tap: true) == .openInSafari(web), "a tapped web link opens in Safari, not here")
        #expect(go(URL(string: "tel:123"), tap: true) == .cancel)
        #expect(go(theirs, tap: true) == .cancel)
        #expect(go(next, main: false) == .allow && go(web, main: false) == .cancel, "a frame loads only the artifact's files")
        #expect(go(nil, first: true) == .cancel)
    }
}

/// The scheme handler is the only way a page gets a file.
struct ArtifactSchemeHandlerTests {
    private let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))
    private let artifact = UUID(), other = UUID()

    private func load(_ url: URL?, policy: Bool = true) async throws -> (HTTPURLResponse?, Data) {
        let handler = ArtifactSchemeHandler(artifact: artifact, files: files, sendsPolicy: policy)
        var response: HTTPURLResponse?
        var data = Data()
        for try await part in handler.reply(for: URLRequest(url: try #require(url))) {
            switch part {
            case .response(let value): response = value as? HTTPURLResponse
            case .data(let value): data.append(value)
            @unknown default: break
            }
        }
        return (response, data)
    }

    @Test func itServesTheArtifactsOwnFileWithItsTypeAndThePolicy() async throws {
        try files.write("<h1>Hi</h1>", to: "index.html", in: artifact)
        let (response, data) = try await load(ArtifactViewerLogic.url(of: "index.html", in: artifact))
        #expect(data == Data("<h1>Hi</h1>".utf8))
        #expect(response?.statusCode == 200 && response?.value(forHTTPHeaderField: "Content-Type") == "text/html; charset=utf-8")
        #expect(response?.value(forHTTPHeaderField: "Content-Security-Policy") == ArtifactViewerLogic.contentSecurityPolicy(for: artifact))
        let (bare, _) = try await load(ArtifactViewerLogic.url(of: "index.html", in: artifact), policy: false)
        #expect(bare?.value(forHTTPHeaderField: "Content-Security-Policy") == nil)
    }

    @Test func anotherArtifactsFileAClimbingPathOrAMissingFileFails() async throws {
        try files.write("TOP-SECRET", to: "secret.txt", in: other)
        let host = artifact.uuidString.lowercased(), otherHost = other.uuidString.lowercased()
        for text in ["ar-artifact://\(otherHost)/secret.txt", "ar-artifact://\(host)/../\(otherHost)/secret.txt", "ar-artifact://\(host)/none.html"] {
            await #expect(throws: URLError.self, "\(text)") { try await load(URL(string: text)) }
        }
    }
}

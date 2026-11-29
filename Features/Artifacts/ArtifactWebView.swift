import SwiftUI
import WebKit

/// Which sandbox layers a page gets. Both, always, except in the UI tests that prove each layer alone keeps a page off the
/// web (`DemoArtifacts.sandboxLayers`, demo data only).
struct ArtifactSandboxLayers: Equatable, Sendable {
    var contentRules = true
    var contentSecurityPolicy = true
}

/// Serves one artifact's files to its page, and nothing else: another artifact, another scheme or a path that climbs out
/// gets an error.
struct ArtifactSchemeHandler: URLSchemeHandler {
    let artifact: UUID
    let files: ArtifactFiles
    var sendsPolicy = true

    func reply(for request: URLRequest) -> AsyncThrowingStream<URLSchemeTaskResult, any Error> {
        AsyncThrowingStream { continuation in
            guard let url = request.url, let path = ArtifactViewerLogic.path(of: url, in: artifact),
                  let data = files.data(of: path, in: artifact) else {
                continuation.finish(throwing: URLError(.fileDoesNotExist))
                return
            }
            var headers = ["Content-Type": ArtifactViewerLogic.mimeType(of: path)]
            if sendsPolicy { headers["Content-Security-Policy"] = ArtifactViewerLogic.contentSecurityPolicy(for: artifact) }
            if let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) {
                continuation.yield(.response(response))
            }
            continuation.yield(.data(data))
            continuation.finish()
        }
    }
}

/// Lets the page load its entry, then moves it only on a tap (`ArtifactViewerLogic.navigation`).
@MainActor
struct ArtifactNavigationDecider: WebPage.NavigationDeciding {
    let artifact: UUID
    let javaScript: Bool
    private var loaded = false

    init(artifact: UUID, javaScript: Bool) {
        self.artifact = artifact
        self.javaScript = javaScript
    }

    mutating func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        preferences.allowsContentJavaScript = javaScript
        let mainFrame = action.target?.isMainFrame != false
        switch ArtifactViewerLogic.navigation(
            to: action.request.url, linkTap: action.navigationType == .linkActivated, mainFrame: mainFrame, firstLoad: !loaded,
            artifact: artifact) {
        case .allow:
            if mainFrame { loaded = true }
            return .allow
        case .cancel:
            return .cancel
        case .openInSafari(let url):
            _ = await UIApplication.shared.open(url)
            return .cancel
        }
    }
}

/// An artifact's page in a sandbox: no stored website data, files only from its own folder, no http(s) (a content rule
/// list and a Content-Security-Policy), no script message handlers. SwiftUI's `WebView`, which takes a scheme handler,
/// a content rule list and a navigation decider, so no UIKit view is needed.
struct ArtifactWebView: View {
    let artifact: UUID
    let entryPath: String
    let javaScript: Bool
    var files: ArtifactFiles = .shared
    var layers = DemoArtifacts.sandboxLayers

    @State private var page: WebPage?
    @State private var failed = false

    var body: some View {
        Group {
            if let page {
                WebView(page).accessibilityIdentifier("artifact.web")
            } else if failed {
                ContentUnavailableView("This artifact can't be shown", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .task {
            page = await makePage()
            failed = page == nil
        }
    }

    /// Nil when the content rules do not compile: the page then does not load at all, rather than load with one layer.
    private func makePage() async -> WebPage? {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultNavigationPreferences.allowsContentJavaScript = javaScript
        guard let scheme = URLScheme(ArtifactViewerLogic.scheme), let url = ArtifactViewerLogic.url(of: entryPath, in: artifact) else { return nil }
        configuration.urlSchemeHandlers[scheme] = ArtifactSchemeHandler(artifact: artifact, files: files, sendsPolicy: layers.contentSecurityPolicy)
        if layers.contentRules {
            let store = WKContentRuleListStore.default()
            guard let rules = try? await store?.compileContentRuleList(
                forIdentifier: "artifact-sandbox", encodedContentRuleList: ArtifactViewerLogic.contentRules) else { return nil }
            configuration.userContentController.add(rules)
        }
        let page = WebPage(configuration: configuration, navigationDecider: ArtifactNavigationDecider(artifact: artifact, javaScript: javaScript))
        _ = page.load(URLRequest(url: url))
        return page
    }
}

import SwiftUI
import WebKit

/// A device artifact's page or SVG. It waits for the rule list that blocks the web, so the page never loads without it.
struct ArtifactWebView: View {
    let file: URL
    let folder: URL
    @State private var rules: WKContentRuleList?
    @State private var failed = false

    /// Blocks every request that would leave the device.
    private static let blockTheWeb = ##"""
        [{"trigger":{"url-filter":"^http:"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^https:"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^ws:"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^wss:"},"action":{"type":"block"}}]
        """##

    var body: some View {
        Group {
            if let rules {
                LocalPage(file: file, folder: folder, rules: rules)
            } else if failed {
                ContentUnavailableView("Can't Show This Page", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .task {
            let compiled: WKContentRuleList? = try? await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "artifact-device-only", encodedContentRuleList: Self.blockTheWeb)
            rules = compiled
            failed = compiled == nil
        }
    }
}

// A UIKit web view because SwiftUI's WebView has no load that limits file access to one folder. The page is text a model
// wrote, so it gets the least it needs: it reads only its own artifact's folder, the rule list and the navigation check
// stop every request to the web (it cannot fetch a tracker or send what it shows to a server), and nothing it stores is kept.
private struct LocalPage: UIViewRepresentable {
    let file: URL
    let folder: URL
    let rules: WKContentRuleList

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(rules)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.accessibilityIdentifier = "artifacts.viewer.page"
        view.loadFileURL(file, allowingReadAccessTo: folder)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            let scheme = navigationAction.request.url?.scheme ?? ""
            return ["file", "about", "data", "blob"].contains(scheme) ? .allow : .cancel
        }
    }
}

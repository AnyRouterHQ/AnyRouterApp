import Foundation

/// How the viewer shows an artifact, and the sandbox of a page: it reads only its own artifact's files, reaches nothing on
/// the web, and moves only when the user taps a link.
enum ArtifactViewerLogic {
    enum Renderer: Equatable {
        case web(javaScript: Bool)
        case markdown
        case source
    }

    /// Mermaid, React, sheets, whiteboards, design boards and animations show their source for now.
    static func renderer(for kind: ArtifactKind) -> Renderer {
        switch kind {
        case .page: .web(javaScript: true)
        // The Kinds table: an SVG shows "as an image. Scripts in it do not run."
        case .image: .web(javaScript: false)
        case .markdown, .document, .slides: .markdown
        case .diagram, .react, .sheet, .whiteboard, .design, .motion, .code: .source
        }
    }

    /// The Visibility menu's words (https://anyrouter.dev/artifacts.md, Visibility).
    static func label(for visibility: ArtifactVisibility) -> String {
        switch visibility {
        case .private: "Private"
        case .unlisted: "Unlisted"
        case .public: "Public"
        }
    }

    /// The scheme the viewer serves files under. Each artifact is its own origin: `ar-artifact://<local id>/<path>`.
    static let scheme = "ar-artifact"

    static func url(of path: String, in artifact: UUID) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host(of: artifact)
        parts.path = "/" + path
        return parts.url
    }

    /// The file a request asks for, or nil for another scheme, another artifact or a path `ArtifactPaths` refuses.
    static func path(of url: URL, in artifact: UUID) -> String? {
        guard url.scheme == scheme, url.host()?.lowercased() == host(of: artifact) else { return nil }
        let path = String(url.path(percentEncoded: false).dropFirst())
        return ArtifactPaths.problem(with: path) == nil ? path : nil
    }

    private static func host(of artifact: UUID) -> String { artifact.uuidString.lowercased() }

    static func mimeType(of path: String) -> String {
        switch (path.lowercased() as NSString).pathExtension {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "avif": return "image/avif"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "html": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml; charset=utf-8"
        case "md": return "text/markdown; charset=utf-8"
        case "csv": return "text/csv; charset=utf-8"
        default: return "text/plain; charset=utf-8"
        }
    }

    /// Sent with every file. Only the artifact's own origin, inline code, `data:` and `blob:`: no http(s) of any kind, no
    /// form posts. The content rule list blocks the same loads again, so either layer alone keeps a page off the web.
    static func contentSecurityPolicy(for artifact: UUID) -> String {
        "default-src 'self' \(scheme)://\(host(of: artifact)) 'unsafe-inline' 'unsafe-eval' data: blob:; form-action 'none'; base-uri 'self'"
    }

    /// WebKit content rules that block every http(s) and WebSocket load of a page.
    static let contentRules = ##"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}}]"##

    enum Navigation: Equatable {
        case allow
        case cancel
        case openInSafari(URL)
    }

    /// The main frame loads the entry once. After that it moves only on a link tap: inside the artifact it follows the
    /// link, a web link opens in Safari, anything else stays put. A frame inside the page may load the artifact's own files.
    static func navigation(to url: URL?, linkTap: Bool, mainFrame: Bool, firstLoad: Bool, artifact: UUID) -> Navigation {
        guard let url else { return .cancel }
        let inside = path(of: url, in: artifact) != nil
        if !mainFrame || firstLoad { return inside ? .allow : .cancel }
        guard linkTap else { return .cancel }
        if inside { return .allow }
        return ["http", "https"].contains(url.scheme?.lowercased()) ? .openInSafari(url) : .cancel
    }
}

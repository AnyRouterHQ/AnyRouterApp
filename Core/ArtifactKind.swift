import Foundation

/// How an artifact's entry file renders. The extension decides, as in the Kinds table of
/// https://anyrouter.dev/docs/api-reference/artifacts#kinds.
enum ArtifactKind: String, Codable, Sendable, CaseIterable {
    case page, markdown, slides, document, image, diagram, react, sheet, whiteboard, design, motion, code

    /// In match order: a longer suffix first, so `.sheet.json` wins over `.json` and `.slides.md` over `.md`.
    private static let suffixes: [(suffix: String, kind: ArtifactKind)] = [
        (".slides.md", .slides), (".doc.md", .document), (".sheet.json", .sheet), (".whiteboard.json", .whiteboard),
        (".design.json", .design), (".motion.json", .motion), (".html", .page), (".md", .markdown), (".svg", .image),
        (".mmd", .diagram), (".mermaid", .diagram), (".jsx", .react), (".tsx", .react),
    ]

    /// The source files the Kinds table shows as highlighted code.
    static let sourceExtensions: Set<String> = [
        "py", "ts", "sh", "bash", "sql", "go", "rs", "rb", "java", "kt", "swift", "c", "h", "cpp", "hpp", "cs", "php", "lua",
        "yaml", "yml", "toml",
    ]

    /// The kind an entry at `path` opens as, or nil when it cannot be the entry. `.js`, `.mjs`, `.css`, `.json`, `.csv`
    /// and `.txt` are files a page loads, never the entry (the guide's Kinds rule).
    static func of(entryPath path: String) -> ArtifactKind? {
        let lower = path.lowercased()
        if let match = suffixes.first(where: { lower.hasSuffix($0.suffix) }) { return match.kind }
        return sourceExtensions.contains((lower as NSString).pathExtension) ? .code : nil
    }
}

/// The rules every file path of an artifact follows, from the limits and allowed types of
/// https://anyrouter.dev/docs/api-reference/artifacts#limits.
enum ArtifactPaths {
    /// "Path length: 200 characters".
    static let maxLength = 200
    /// "One version: 200 files".
    static let maxFiles = 200
    /// "Allowed file types": pages, scripts, data, images, fonts and the source extensions of the Kinds table.
    static let allowedExtensions: Set<String> = Set([
        "html", "md", "jsx", "tsx", "css", "js", "mjs", "json", "txt", "csv", "png", "jpg", "jpeg", "gif", "webp", "avif", "svg",
        "woff2", "ico", "mmd", "mermaid",
    ]).union(ArtifactKind.sourceExtensions)

    /// Why `path` cannot be a file of an artifact, or nil when it can. No leading `/`, no empty, `.` or `..` segment and no
    /// backslash, so a file never lands outside its artifact's folder.
    static func problem(with path: String) -> String? {
        if path.isEmpty || path.count > maxLength { return "A file path has 1 to \(maxLength) characters." }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        if path.contains("\\") || segments.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) {
            return "\(path) is not a relative path inside the artifact."
        }
        guard allowedExtensions.contains((path.lowercased() as NSString).pathExtension) else {
            return "\(path) is not a file type an artifact takes."
        }
        return nil
    }

    /// Why `paths` with `entry` is not a valid file set, or nil. The local twin of the server's `invalid_entry` and
    /// `too_many_files`: the entry is one of the files and has a kind.
    static func problem(paths: [String], entry: String) -> String? {
        if paths.count > maxFiles { return "An artifact has at most \(maxFiles) files." }
        if let bad = paths.lazy.compactMap(problem(with:)).first { return bad }
        guard paths.contains(entry) else { return "The entry \(entry) is not one of the files." }
        guard ArtifactKind.of(entryPath: entry) != nil else {
            return "\(entry) cannot be the entry: use .html, .md, .svg, .jsx, .tsx, .mmd, .sheet.json, .whiteboard.json or a source file."
        }
        return nil
    }
}

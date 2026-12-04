import Foundation

/// `find_files`: the files the chats saved in the app's workspace, by words in a file's name or text (device tools D5).
/// Only that folder is read. A card asks before every search, because no system setting stands behind it.
struct FindFilesTool: BuiltInTool {
    static let defaultLimit = 10
    static let maxLimit = 25
    static let maxVisited = 5_000
    static let maxTextBytes = 256_000
    static let snippetRadius = 40

    var root: @Sendable () throws -> URL = WorkspaceFiles.root
    var timeZone: TimeZone = .autoupdatingCurrent

    let name = "find_files"
    let title = "Find files"
    let summary = "Find saved files by name or text"
    let description = "Find files the chats saved in the app's workspace, newest first, by words in the file name or in its text. The paths it lists can be read with workspace_read."
    let schema: JSONSchema = #"{"type":"object","properties":{"query":{"type":"string","description":"Words the file name or its text has."},"limit":{"type":"integer","description":"How many files, 1 to 25. Default 10."}},"required":["query"]}"#
    let sideEffect: ToolSideEffect = .sensitiveRead
    let permission: DevicePermission? = .files

    struct Match: Equatable {
        var path: String
        var bytes: Int
        var modified: Date?
        var snippet: String?
    }

    func run(_ arguments: JSONValue) async throws -> String {
        guard let query = arguments["query"]?.string else { throw BuiltInToolError("Missing the \"query\" argument.") }
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { throw BuiltInToolError("The \"query\" argument has no words.") }
        let asked = arguments["limit"]?.number.map { Int($0.rounded()) } ?? Self.defaultLimit
        let limit = min(max(asked, 1), Self.maxLimit)
        let (matches, cut) = try Self.scan(root: root(), words: words)
        guard !matches.isEmpty else { return "No saved file has “\(query)” in its name or text." + (cut ? Self.cutNote : "") }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "d MMM yyyy"
        let shown = matches.prefix(limit)
        let header = matches.count > shown.count
            ? "Found \(matches.count) files, showing the newest \(shown.count). Read one with workspace_read:"
            : "Found \(matches.count) \(matches.count == 1 ? "file" : "files"), newest first. Read one with workspace_read:"
        let lines = shown.map { match -> String in
            let facts = [Self.size(match.bytes), match.modified.map(format.string(from:))].compactMap { $0 }.joined(separator: ", ")
            return "- \(match.path) (\(facts))" + (match.snippet.map { ": “\($0)”" } ?? "")
        }
        return ([header] + lines).joined(separator: "\n") + (cut ? Self.cutNote : "")
    }

    private static let cutNote = "\nOnly the first \(maxVisited) files were looked at."

    /// Every file whose path has all the words, or whose text does, newest first; and whether the walk stopped early.
    /// A plain function: a directory enumerator cannot be walked from an async one.
    static func scan(root: URL, words: [String]) throws -> (matches: [Match], cut: Bool) {
        let manager = FileManager.default
        guard let paths = manager.enumerator(atPath: root.path) else { return ([], false) }
        var matches: [Match] = []
        var visited = 0
        for case let path as String in paths {
            try Task.checkCancellation()
            if path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            let full = root.appending(path: path).path
            guard let attributes = try? manager.attributesOfItem(atPath: full), (attributes[.type] as? FileAttributeType) == .typeRegular else { continue }
            visited += 1
            if visited > maxVisited { return (sorted(matches), true) }
            let bytes = (attributes[.size] as? NSNumber)?.intValue ?? 0
            let modified = attributes[.modificationDate] as? Date
            if words.allSatisfy({ path.range(of: $0, options: .caseInsensitive) != nil }) {
                matches.append(Match(path: path, bytes: bytes, modified: modified, snippet: nil))
            } else if bytes > 0, bytes <= maxTextBytes, let data = manager.contents(atPath: full),
                let text = String(data: data, encoding: .utf8),
                words.allSatisfy({ text.range(of: $0, options: .caseInsensitive) != nil }),
                let at = text.range(of: words[0], options: .caseInsensitive) {
                matches.append(Match(path: path, bytes: bytes, modified: modified, snippet: snippet(in: text, around: at)))
            }
        }
        return (sorted(matches), false)
    }

    private static func sorted(_ matches: [Match]) -> [Match] {
        matches.sorted { ($0.modified ?? .distantPast, $1.path) > ($1.modified ?? .distantPast, $0.path) }
    }

    /// The words around the match on one line.
    private static func snippet(in text: String, around range: Range<String.Index>) -> String {
        let start = text.index(range.lowerBound, offsetBy: -snippetRadius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: snippetRadius, limitedBy: text.endIndex) ?? text.endIndex
        return text[start..<end].split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func size(_ bytes: Int) -> String {
        bytes < 1_000 ? "\(bytes) B" : "\(Int((Double(bytes) / 1_000).rounded())) KB"
    }
}

import CryptoKit
import Foundation

/// Where the file tools work. The chats share one folder. Each bot has a folder of its own, beside it and not inside it, so
/// neither a chat nor another bot can reach it.
struct WorkspaceFolders: Sendable {
    static let shared = WorkspaceFolders()

    var base: @Sendable () throws -> URL = {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    func chats() throws -> URL { try made(chatsURL()) }

    func bot(_ id: String) throws -> URL { try made(botURL(id)) }

    func deleteChats() { remove { try chatsURL() } }

    func deleteBot(_ id: String) { remove { try botURL(id) } }

    /// An id can come from the server, so only a plain one is a folder name as it is. The hash of any other is longer than
    /// those, so two bots never share a folder.
    static func folderName(of id: String) -> String {
        let isPlain = id.range(of: #"\A[a-z0-9-]{1,63}\z"#, options: .regularExpression) != nil
        return isPlain ? id : SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func chatsURL() throws -> URL { try base().appendingPathComponent("Workspace", isDirectory: true) }

    private func botURL(_ id: String) throws -> URL {
        try base().appendingPathComponent("BotFiles", isDirectory: true)
            .appendingPathComponent(Self.folderName(of: id), isDirectory: true)
    }

    private func made(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func remove(_ url: () throws -> URL) {
        guard let url = try? url() else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// A tool that works in a folder of files. `ToolRegistry` gives a bot's tools the bot's own folder.
protocol FolderTool: BuiltInTool {
    var root: @Sendable () throws -> URL { get set }
}

extension FolderTool {
    func working(in root: @escaping @Sendable () throws -> URL) -> any BuiltInTool {
        var copy = self
        copy.root = root
        return copy
    }
}

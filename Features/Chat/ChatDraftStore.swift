import Foundation

/// What is written in a chat's composer and not sent yet.
struct ChatDraft: Codable, Equatable, Sendable {
    var text = ""
    /// Their files wait in the pending folder of `AttachmentStore` until the message is sent.
    var attachments: [ChatAttachment] = []
    var mentions: [QueuedMention] = []
    var presetSkill: String?
    /// The chat has no message yet, so only this draft knows its id.
    var isNewChat = false
    /// `MessageRecord.origin` of the message it becomes.
    var origin: String?
    /// The model picked for a chat that has no message yet.
    var modelID: String?
    /// Nil in a draft from before the app kept it, which counts as text from somewhere else.
    var authorship: MessageAuthorship?

    var isEmpty: Bool { text.allSatisfy(\.isWhitespace) && attachments.isEmpty }
}

/// The unsent message of each chat, one file per chat: `Application Support/drafts/<chat id>.json`. It is there again
/// after the user leaves the chat and after the app was closed.
struct ChatDraftStore: Sendable {
    let root: URL

    static let shared = ChatDraftStore(root: URL.applicationSupportDirectory.appending(path: "drafts", directoryHint: .isDirectory))

    func draft(for chat: UUID) -> ChatDraft? { Self.read(url(for: chat)) }

    /// An empty draft leaves no file.
    func save(_ draft: ChatDraft, for chat: UUID) {
        guard !draft.isEmpty, let data = try? JSONEncoder().encode(draft) else { return remove(chat) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? data.write(to: url(for: chat), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(_ chat: UUID) { try? FileManager.default.removeItem(at: url(for: chat)) }

    /// The chat is deleted, and the files that wait for its unsent message go too.
    func discard(_ chat: UUID, files: AttachmentStore) {
        draft(for: chat)?.attachments.forEach { files.remove($0) }
        remove(chat)
    }

    func removeAll() { try? FileManager.default.removeItem(at: root) }

    /// The unsent new chat that was written last: New Chat shows it again. `open` are the chats that a screen has already.
    func unsentNewChat(except open: Set<UUID> = []) -> UUID? {
        saved.filter { !open.contains($0.chat) && Self.read($0.url)?.isNewChat == true }.max { $0.date < $1.date }?.chat
    }

    /// The pending files that a draft still names.
    var attachmentPaths: Set<String> {
        Set(saved.compactMap { Self.read($0.url) }.flatMap(\.attachments).map(\.relativePath))
    }

    private var saved: [(chat: UUID, url: URL, date: Date)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.compactMap { url in
            guard let chat = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            else { return nil }
            return (chat, url, date)
        }
    }

    private func url(for chat: UUID) -> URL { root.appending(path: "\(chat.uuidString).json") }

    private static func read(_ url: URL) -> ChatDraft? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(ChatDraft.self, from: $0) }
    }
}

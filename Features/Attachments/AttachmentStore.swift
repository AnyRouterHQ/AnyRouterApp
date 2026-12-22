import Foundation

/// Files of attachments, one folder per thread: `Application Support/attachments/<thread id>/<id>.<ext>`.
/// New attachments wait in `_pending` until the first send creates the thread.
struct AttachmentStore: Sendable {
    static let pendingFolder = "_pending"

    let root: URL

    static let shared = AttachmentStore(root: defaultRoot)

    static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(path: "attachments", directoryHint: .isDirectory)
    }

    init(root: URL) { self.root = root }

    func write(_ data: Data, id: UUID, fileExtension: String, folder: String = AttachmentStore.pendingFolder) throws -> String {
        let directory = root.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var relative = "\(folder)/\(id.uuidString)"
        if !fileExtension.isEmpty { relative += ".\(fileExtension)" }
        let url = root.appending(path: relative)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Chat files are not worth backing up to iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = url
        try? excluded.setResourceValues(values)
        return relative
    }

    func data(for attachment: ChatAttachment) -> Data? {
        try? Data(contentsOf: attachment.url(in: root))
    }

    func adopt(_ attachment: ChatAttachment, intoThread thread: UUID) throws -> ChatAttachment {
        let name = (attachment.relativePath as NSString).lastPathComponent
        let folder = thread.uuidString
        // Already there (a send that failed halfway): moving it onto itself would delete it.
        if attachment.relativePath.hasPrefix(folder + "/") { return attachment }
        let directory = root.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appending(path: name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: attachment.url(in: root), to: destination)
        var moved = attachment
        moved.relativePath = "\(folder)/\(name)"
        return moved
    }

    func exists(_ attachment: ChatAttachment) -> Bool {
        FileManager.default.fileExists(atPath: attachment.url(in: root).path)
    }

    func remove(_ attachment: ChatAttachment) {
        try? FileManager.default.removeItem(at: attachment.url(in: root))
    }

    func deleteThread(_ thread: UUID) {
        try? FileManager.default.removeItem(at: root.appending(path: thread.uuidString, directoryHint: .isDirectory))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Removes files that were attached in an earlier run and never sent, but not those that a draft still names. The folder
    /// is listed before the drafts are read, so a file attached meanwhile is not taken for an old one.
    func purgePending(keeping drafted: () -> Set<String> = { [] }) {
        let folder = root.appending(path: Self.pendingFolder, directoryHint: .isDirectory)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let kept = drafted()
        for name in names where !kept.contains("\(Self.pendingFolder)/\(name)") {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}

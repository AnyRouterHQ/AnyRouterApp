import Foundation

/// The page AnyRouter drew for an artifact at its last open, kept so the next open shows something at once:
/// `Caches/ArtifactPreviews/<id>/index.html`. One folder per artifact, so the web view that shows a page reads no other.
struct ArtifactPreviewCache: Sendable {
    let root: URL

    static let shared = ArtifactPreviewCache(
        root: URL.cachesDirectory.appending(path: "ArtifactPreviews", directoryHint: .isDirectory))

    /// Nil unless the id is letters, digits, `-` and `_`: it becomes a folder name.
    func folder(of id: String) -> URL? {
        let safe = !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        return safe ? root.appending(path: id, directoryHint: .isDirectory) : nil
    }

    func page(of id: String) -> URL? {
        guard let file = folder(of: id)?.appending(path: "index.html"), FileManager.default.fileExists(atPath: file.path) else {
            return nil
        }
        return file
    }

    /// Every saved page. They are the private pages of the signed-in account, so sign-out and Delete All remove them.
    func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }

    func store(_ data: Data, for id: String) {
        guard let folder = folder(of: id) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: "index.html"), options: .atomic)
    }
}

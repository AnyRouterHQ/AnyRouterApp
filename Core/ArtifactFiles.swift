import Foundation

/// The files of local artifacts: `Application Support/Artifacts/<local id>/<path>`. SwiftData keeps only the record.
/// Every path passes `ArtifactPaths` first, so nothing is read or written outside one artifact's folder.
struct ArtifactFiles: Sendable {
    let root: URL

    /// The app's own folder. Tests pass a temporary one.
    static let shared = ArtifactFiles(root: URL.applicationSupportDirectory.appending(path: "Artifacts", directoryHint: .isDirectory))

    func folder(of artifact: UUID) -> URL {
        root.appending(path: artifact.uuidString, directoryHint: .isDirectory)
    }

    /// Nil for a path `ArtifactPaths` refuses.
    func url(of path: String, in artifact: UUID) -> URL? {
        ArtifactPaths.problem(with: path) == nil ? folder(of: artifact).appending(path: path) : nil
    }

    func write(_ text: String, to path: String, in artifact: UUID) throws {
        try write(Data(text.utf8), to: path, in: artifact)
    }

    func write(_ data: Data, to path: String, in artifact: UUID) throws {
        guard let url = url(of: path, in: artifact) else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func data(of path: String, in artifact: UUID) -> Data? {
        url(of: path, in: artifact).flatMap { try? Data(contentsOf: $0) }
    }

    func remove(_ path: String, in artifact: UUID) {
        guard let url = url(of: path, in: artifact) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func delete(_ artifact: UUID) {
        try? FileManager.default.removeItem(at: folder(of: artifact))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: root)
    }
}

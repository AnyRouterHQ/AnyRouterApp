import CryptoKit
import Foundation

/// The last `GET /models` answer. The launch shows it before the network answers, and a refresh sends its ETag.
/// One file holds both, so a body never meets another body's ETag: one line of JSON (`Stamp`), then the body as it came.
/// The body, and not the models read from it, so a newer app finds the fields an older one did not read.
actor ModelCatalogCache {
    /// The request that a body answers. The list depends on the key, which is kept only as a hash.
    struct Stamp: Codable, Sendable {
        let url: URL
        let account: String?
        var etag: String?

        init(url: URL, key: String?) {
            self.url = url
            account = key.map { Data(SHA256.hash(data: Data($0.utf8))).base64EncodedString() }
        }

        func answers(_ other: Stamp) -> Bool { url == other.url && account == other.account }

        func with(etag: String?) -> Stamp {
            var stamp = self
            stamp.etag = etag
            return stamp
        }
    }

    struct Saved: Sendable {
        let stamp: Stamp
        /// Decoded once, off the main thread. Nil when the body is not a catalog.
        let models: Task<[ModelKind: [ModelDescriptor]]?, Never>
    }

    static let standardFile = URL.cachesDirectory.appending(path: "CloudModels/catalog")

    private let file: URL?
    private var saved: Saved?
    private var isRead = false
    /// Goes up at each `forget()`, so an answer that was on its way at a sign-out is not saved after it.
    private var epoch = 0

    /// Without a file the answer lives as long as the cache.
    init(file: URL? = nil) {
        self.file = file
    }

    /// The saved answer, and the epoch to hand back to `save`. Returns before the body is decoded, so a request need not wait.
    func open() -> (saved: Saved?, epoch: Int) {
        if !isRead {
            isRead = true
            saved = file.flatMap(Self.read)
        }
        return (saved, epoch)
    }

    func save(_ body: Data, models: [ModelKind: [ModelDescriptor]], stamp: Stamp, epoch: Int) {
        guard epoch == self.epoch else { return }
        saved = Saved(stamp: stamp, models: Task { models })
        guard let file, let line = try? JSONEncoder().encode(stamp) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (line + [Self.newline] + body).write(to: file, options: .atomic)
    }

    func forget() {
        epoch += 1
        isRead = true
        saved = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private static let newline = UInt8(ascii: "\n")

    private static func read(_ file: URL) -> Saved? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), let end = data.firstIndex(of: newline),
              let stamp = try? JSONDecoder().decode(Stamp.self, from: data[..<end]) else { return nil }
        let body = data[(end + 1)...]
        return Saved(stamp: stamp, models: Task.detached(priority: .userInitiated) {
            ModelsResponse.models(in: body, usable: stamp.account != nil)
        })
    }
}

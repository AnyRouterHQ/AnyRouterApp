import Foundation
@testable import AnyRouter

struct FakeHTTP: HTTPFetching {
    let handler: @Sendable (URLRequest) throws -> (Data, Int)

    init(status: Int = 200, body: String = "") {
        handler = { _ in (Data(body.utf8), status) }
    }

    init(handler: @escaping @Sendable (URLRequest) throws -> (Data, Int)) {
        self.handler = handler
    }

    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, status) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (data, response)
    }
}

func makeTempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "anyrouter-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func sampleGGUF(repo: String = "org/model-GGUF", file: String = "model-Q4_K_M.gguf", order: Int? = nil, title: String = "Model") -> CatalogEntry {
    CatalogEntry(repo: repo, format: .gguf, file: file, title: title, sizeBytes: 1_000, order: order)
}

func sampleMLX(repo: String = "org/model-4bit", order: Int? = nil, title: String = "Model MLX") -> CatalogEntry {
    CatalogEntry(repo: repo, format: .mlx, title: title, sizeBytes: 2_000, order: order)
}

/// Installs `entry` with one small placeholder file, enough for the engine to list it.
func installPlaceholder(_ entry: CatalogEntry, path: String, in storage: LocalModelStorage) throws {
    let url = storage.partialFileURL(forEntryID: entry.id, path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("data".utf8).write(to: url)
    try ModelInstaller.verifyAndInstall(DownloadJobRecord(entry: entry, files: [HFFile(path: path, size: 4)]), storage: storage)
}

private final class TinyLlamaAnchor {}

private struct MissingFixture: Error {}

/// stories260K: a real llama.cpp model small enough for unit tests.
func tinyLlamaEntry() -> CatalogEntry {
    CatalogEntry(repo: "ggml-org/tiny-llamas", format: .gguf, file: "stories260K.gguf", title: "Tiny", quantization: "F32")
}

/// Installs the stories260K fixture as `tinyLlamaEntry()`.
func installTinyLlama(in storage: LocalModelStorage) throws {
    let entry = tinyLlamaEntry()
    guard let source = Bundle(for: TinyLlamaAnchor.self).url(forResource: "stories260K", withExtension: "gguf") else {
        throw MissingFixture()
    }
    let target = storage.partialFileURL(forEntryID: entry.id, path: "stories260K.gguf")
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: target)
    let size = (try FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value ?? 0
    try ModelInstaller.verifyAndInstall(
        DownloadJobRecord(entry: entry, files: [HFFile(path: "stories260K.gguf", size: size)]), storage: storage)
}

/// A catalog with no models, so nothing is fetched.
func emptyCatalogService() -> CatalogService {
    CatalogService(
        bundled: { CatalogDocument(schemaVersion: 1, updatedAt: nil, models: []) },
        cacheDirectory: makeTempDirectory(), settings: { CatalogSettings() })
}

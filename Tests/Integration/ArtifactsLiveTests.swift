import XCTest

@testable import AnyRouter

/// Artifacts U8 live check against AnyRouter, with the app's own client: list one artifact, publish a one-file page
/// (private), read it back, then delete it. It settles two things the docs leave open: that an inference key
/// (`sk-ar-…`, what sign-in gives the app) may use Artifacts, and the shape of `GET /artifacts/{id}`, whose top-level keys
/// it prints (never values). Opt-in: it needs ANYROUTER_E2E_API_KEY and is skipped without it, so CI stays offline.
final class ArtifactsLiveTests: XCTestCase {
    func testAnInferenceKeyListsPublishesPrivatelyReadsAndDeletes() async throws {
        let key = ProcessInfo.processInfo.environment["ANYROUTER_E2E_API_KEY"] ?? ""
        try XCTSkipIf(key.isEmpty, "ANYROUTER_E2E_API_KEY is not set")
        let client = AnyRouterArtifacts(tokens: FakeTokens(key))
        print("U8 live: key kind \(key.hasPrefix("sk-ar-") ? "inference" : key.hasPrefix("ak_") ? "management" : "other")")

        let page = try await client.list(cursor: nil, limit: 1)
        XCTAssertLessThanOrEqual(page.items.count, 1)

        let page1 = Data("<!doctype html><title>U8 live check</title><h1>U8</h1>".utf8)
        let published = try await client.publish(title: "U8 live check", entryPath: "index.html", files: ["index.html": page1])
        XCTAssertEqual(published.visibility, .private, "the app publishes private")
        XCTAssertEqual(published.version, 1)

        do {
            var request = URLRequest(url: AnyRouterConfig.standard.baseURL.appending(path: "artifacts/\(published.id)"))
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let (raw, _) = try await URLSession.shared.data(for: request)
            let root = JSONValue.parse(String(decoding: raw, as: UTF8.self))
            print("U8 live: read keys \(root?.object?.keys.sorted() ?? [])")
            print("U8 live: files element \(root?["files"]?.array?.first.map { $0.string != nil ? "path" : "object \($0.object?.keys.sorted() ?? [])" } ?? "none")")

            let read = try await client.artifact(id: published.id)
            XCTAssertEqual(read.id, published.id)
            XCTAssertEqual(read.visibility, .private)
            XCTAssertTrue(read.files.contains("index.html"), "the read lists the file: \(read.files)")
            let source = try await client.file(id: published.id, path: "index.html")
            XCTAssertEqual(source, page1)
        } catch {
            try? await client.delete(id: published.id)
            throw error
        }
        try await client.delete(id: published.id)
    }
}

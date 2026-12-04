import Foundation
import Testing
@testable import AnyRouter

/// The saved page of an artifact is what its next open shows first, so it must come back as it was stored, one folder
/// per artifact, and an id that is not a plain name must never become a path.
struct ArtifactPreviewCacheTests {
    private let cache = ArtifactPreviewCache(root: makeTempDirectory().appending(path: "ArtifactPreviews"))

    @Test func aStoredPageComesBackAndANewOneReplacesIt() throws {
        #expect(cache.page(of: "k3Vx9_-b") == nil)
        cache.store(Data("<h1>one</h1>".utf8), for: "k3Vx9_-b")
        let file = try #require(cache.page(of: "k3Vx9_-b"))
        #expect(try Data(contentsOf: file) == Data("<h1>one</h1>".utf8))
        #expect(file.deletingLastPathComponent().path == cache.folder(of: "k3Vx9_-b")?.path)
        cache.store(Data("<h1>two</h1>".utf8), for: "k3Vx9_-b")
        #expect(try Data(contentsOf: file) == Data("<h1>two</h1>".utf8))
        #expect(cache.page(of: "other") == nil, "each artifact has its own folder")
    }

    @Test func anIDThatIsNotAPlainNameIsNeverAPath() {
        for id in ["", "../up", "a/b", "a b", "caf\u{E9}", "a.b"] {
            #expect(cache.folder(of: id) == nil, "\(id)")
            cache.store(Data("x".utf8), for: id)
            #expect(cache.page(of: id) == nil, "\(id)")
        }
        #expect(!FileManager.default.fileExists(atPath: cache.root.path), "nothing was written")
    }

    @Test func removeAllTakesEveryStoredPageAndIsSafeWhenThereIsNone() {
        cache.removeAll()
        cache.store(Data("a".utf8), for: "one")
        cache.store(Data("b".utf8), for: "two")
        cache.removeAll()
        #expect(cache.page(of: "one") == nil)
        #expect(cache.page(of: "two") == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.root.path))
    }

    @Test func theSharedCacheIsInTheCachesFolder() {
        #expect(ArtifactPreviewCache.shared.root.path.hasPrefix(URL.cachesDirectory.path))
    }
}

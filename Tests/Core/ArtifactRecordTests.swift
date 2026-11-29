import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The kind table, the path rules and the file folder of local artifacts. The rules come from the public guide
/// (https://anyrouter.dev/docs/api-reference/artifacts): a file the app saves must be one the server would take.
struct ArtifactKindTests {
    @Test func theEntryExtensionPicksTheKindWithTheLongestSuffixFirst() {
        let table: [(String, ArtifactKind)] = [
            ("index.html", .page), ("README.md", .markdown), ("deck.slides.md", .slides), ("plan.doc.md", .document),
            ("logo.SVG", .image), ("flow.mmd", .diagram), ("flow.mermaid", .diagram), ("App.jsx", .react), ("App.tsx", .react),
            ("prices.sheet.json", .sheet), ("board.whiteboard.json", .whiteboard), ("frames.design.json", .design),
            ("clip.motion.json", .motion), ("main.py", .code), ("lib/server.swift", .code), ("config.toml", .code),
        ]
        for (path, kind) in table { #expect(ArtifactKind.of(entryPath: path) == kind, "\(path)") }
    }

    @Test func filesAPageLoadsAreNeverTheEntry() {
        for path in ["app.js", "app.mjs", "style.css", "data.json", "rows.csv", "notes.txt", "photo.png", "Makefile"] {
            #expect(ArtifactKind.of(entryPath: path) == nil, "\(path)")
        }
    }
}

struct ArtifactPathsTests {
    @Test func aPathStaysInsideItsArtifact() {
        for path in ["../secret.html", "a/../../b.html", "/etc/x.html", "a//b.html", "./a.html", "a\\b.html", ""] {
            #expect(ArtifactPaths.problem(with: path) != nil, "\(path)")
        }
        #expect(ArtifactPaths.problem(with: "css/site.css") == nil)
        #expect(ArtifactPaths.problem(with: "index.html") == nil)
    }

    @Test func aPathHasAtMost200CharactersAndAnAllowedType() {
        #expect(ArtifactPaths.problem(with: String(repeating: "a", count: 197) + ".md") == nil, "200 characters is the limit")
        #expect(ArtifactPaths.problem(with: String(repeating: "a", count: 198) + ".md") != nil)
        #expect(ArtifactPaths.problem(with: "img/photo.png") == nil && ArtifactPaths.problem(with: "fonts/a.woff2") == nil)
        #expect(ArtifactPaths.problem(with: "setup.exe")?.contains("not a file type") == true)
        #expect(ArtifactPaths.problem(with: "run") != nil)
    }

    @Test func aFileSetNeedsAnEntryThatIsOneOfItsFilesAndHasAKind() {
        #expect(ArtifactPaths.problem(paths: ["index.html", "app.js"], entry: "index.html") == nil)
        #expect(ArtifactPaths.problem(paths: ["index.html"], entry: "main.html")?.contains("not one of the files") == true)
        #expect(ArtifactPaths.problem(paths: ["index.html", "app.js"], entry: "app.js")?.contains("cannot be the entry") == true)
        #expect(ArtifactPaths.problem(paths: ["index.html", "../x.js"], entry: "index.html")?.contains("../x.js") == true)
        let many = (0...ArtifactPaths.maxFiles).map { "f\($0).txt" } + ["index.html"]
        #expect(ArtifactPaths.problem(paths: many, entry: "index.html")?.contains("at most 200") == true)
    }
}

struct ArtifactFilesTests {
    private let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))

    @Test func filesAreWrittenAndReadInTheirArtifactsFolder() throws {
        let id = UUID()
        try files.write("<h1>Hi</h1>", to: "index.html", in: id)
        try files.write(Data("body{}".utf8), to: "css/site.css", in: id)
        #expect(files.data(of: "index.html", in: id) == Data("<h1>Hi</h1>".utf8))
        #expect(files.data(of: "css/site.css", in: id) == Data("body{}".utf8))
        #expect(files.url(of: "index.html", in: id) == files.folder(of: id).appending(path: "index.html"))
        #expect(files.data(of: "index.html", in: UUID()) == nil, "another artifact has its own folder")
    }

    @Test func aPathThatClimbsOutIsNeitherWrittenNorRead() throws {
        let id = UUID(), other = UUID()
        try files.write("theirs", to: "secret.txt", in: other)
        #expect(throws: CocoaError.self) { try files.write("x", to: "../\(other.uuidString)/secret.txt", in: id) }
        #expect(files.url(of: "../\(other.uuidString)/secret.txt", in: id) == nil)
        #expect(files.data(of: "../\(other.uuidString)/secret.txt", in: id) == nil)
        files.remove("../\(other.uuidString)/secret.txt", in: id)
        #expect(files.data(of: "secret.txt", in: other) == Data("theirs".utf8))
    }

    @Test func removeDeleteAndDeleteAllDropFiles() throws {
        let id = UUID(), other = UUID()
        try files.write("a", to: "a.md", in: id)
        try files.write("b", to: "b.md", in: id)
        try files.write("c", to: "c.md", in: other)
        files.remove("a.md", in: id)
        #expect(files.data(of: "a.md", in: id) == nil && files.data(of: "b.md", in: id) != nil)
        files.delete(id)
        #expect(files.data(of: "b.md", in: id) == nil && files.data(of: "c.md", in: other) != nil)
        files.deleteAll()
        #expect(files.data(of: "c.md", in: other) == nil)
        #expect(ArtifactFiles.shared.root.lastPathComponent == "Artifacts")
    }
}

@MainActor
struct ArtifactRecordTests {
    @Test func aNewRecordIsAtRevisionOneUnpublishedWithItsKindFromTheEntry() {
        let date = Date(timeIntervalSince1970: 100)
        let record = ArtifactRecord(title: "Chart", entryPath: "index.html", filePaths: ["index.html", "app.js"], createdAt: date)
        #expect(record.revision == 1 && record.createdAt == date && record.updatedAt == date)
        #expect(record.kind == .page && record.filePaths == ["index.html", "app.js"])
        #expect(record.remoteID == nil && record.url == nil && record.visibility == nil && record.message == nil)
        record.entryPath = "data.json"
        #expect(record.kind == .code, "an entry published elsewhere with no kind shows as code")
    }

    @Test func aPublishedRecordHasItsAnyRouterLinkAndVisibility() {
        let record = ArtifactRecord(title: "Chart", entryPath: "index.html", filePaths: ["index.html"])
        record.remoteID = "k3Vx9TqLm2Ab7Zcd"
        record.visibility = .unlisted
        #expect(record.url?.absoluteString == "https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd")
        #expect(record.visibilityRaw == "unlisted" && record.visibility == .unlisted)
        record.visibility = nil
        #expect(record.visibilityRaw == nil)
        #expect(ArtifactVisibility.private.rawValue == "private" && ArtifactVisibility.public.rawValue == "public")
    }

    @Test func aReplyKeepsItsArtifactsAndADeletedReplyLeavesThem() throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let reply = MessageRecord(role: .assistant, content: "Here it is.")
        let artifact = ArtifactRecord(title: "Chart", entryPath: "index.html", filePaths: ["index.html"])
        context.insert(reply)
        context.insert(artifact)
        artifact.message = reply
        try context.save()
        #expect(reply.artifacts.map(\.localID) == [artifact.localID])
        context.delete(reply)
        try context.save()
        let left = try context.fetch(FetchDescriptor<ArtifactRecord>())
        #expect(left.map(\.localID) == [artifact.localID] && left.first?.message == nil)
    }
}

import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// `https://anyrouter.dev/a/<id>` is the artifact link (https://anyrouter.dev/artifacts.md): only that opens in the viewer.
struct ArtifactLinkLogicTests {
    @Test func onlyAnAnyRouterArtifactLinkHasAnID() throws {
        let links = [
            "https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd": "k3Vx9TqLm2Ab7Zcd",
            "https://www.anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd/": "k3Vx9TqLm2Ab7Zcd",
            "https://AnyRouter.dev/a/abc_1-2?raw=1#top": "abc_1-2",
        ]
        for (text, id) in links { #expect(ArtifactLinkLogic.id(from: try #require(URL(string: text))) == id, "\(text)") }
        let others = [
            "http://anyrouter.dev/a/abc", "https://anyrouter.dev/artifacts", "https://anyrouter.dev/a/abc/edit",
            "https://evil.example/a/abc", "https://anyrouter.dev.evil.example/a/abc", "https://anyrouter.dev/a/%E2%9C%93",
            "https://anyrouter.dev/a/" + String(repeating: "a", count: 65), "https://anyrouter.dev/b/abc",
        ]
        for text in others { #expect(ArtifactLinkLogic.id(from: try #require(URL(string: text))) == nil, "\(text)") }
    }

    @Test func aDownloadedEntryIsShownOnlyWhenItIsAPageOrAnSVG() {
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("  <!DOCTYPE html><html></html>".utf8)) == "index.html")
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("<html><body>".utf8)) == "index.html")
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8)) == "index.svg")
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("<?xml version='1.0'?><svg/>".utf8)) == "index.svg")
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("<?xml version='1.0'?><feed/>".utf8)) == nil)
        #expect(ArtifactLinkLogic.entryName(sniffing: Data("# Notes".utf8)) == nil)
    }
}

private final class ListedArtifacts: ArtifactsService, @unchecked Sendable {
    var pages: [String?: ArtifactPage] = [:]
    var read: RemoteArtifact?
    var fileBodies: [String: Data] = [:]
    var downloaded: Data?

    func publish(title: String, entryPath: String, files: [String: Data]) async throws -> PublishedArtifact { throw AnyRouterError.badResponse }
    func publishVersion(id: String, base: Int, files: [String: Data?]) async throws -> PublishedArtifact { throw AnyRouterError.badResponse }
    func setVisibility(id: String, _ visibility: ArtifactVisibility) async throws {}
    func list(cursor: String?, limit: Int) async throws -> ArtifactPage {
        guard let page = pages[cursor] else { throw AnyRouterError.badResponse }
        return page
    }
    func artifact(id: String) async throws -> RemoteArtifact {
        guard let read else { throw ArtifactsError.notFound }
        return read
    }
    func file(id: String, path: String) async throws -> Data {
        guard let body = fileBodies[path] else { throw ArtifactsError.notFound }
        return body
    }
    func download(id: String) async throws -> Data {
        guard let downloaded else { throw ArtifactsError.notFound }
        return downloaded
    }
    func delete(id: String) async throws {}
}

/// The list and a link read the user's artifacts back from AnyRouter onto the phone.
@MainActor
struct ArtifactFetcherTests {
    private let context: ModelContext
    private let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))
    private let links = ArtifactFiles(root: makeTempDirectory().appending(path: "Links"))
    private let service = ListedArtifacts()

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private var fetcher: ArtifactFetcher { ArtifactFetcher(context: context, service: service, files: files, linkFiles: links) }
    private func all() throws -> [ArtifactRecord] { try context.fetch(FetchDescriptor<ArtifactRecord>()) }

    @Test func theListAddsNewArtifactsUpdatesKnownOnesAndDropsListOnlyRowsThatAreGone() async throws {
        let mine = ArtifactRecord(title: "Old title", entryPath: "index.html", filePaths: ["index.html"])
        mine.remoteID = "a"
        let reply = MessageRecord(role: .assistant, content: "")
        context.insert(reply)
        let gone = ArtifactRecord(title: "Gone", entryPath: "index.html", filePaths: [])
        gone.remoteID = "z"
        let local = ArtifactRecord(title: "Draft", entryPath: "index.html", filePaths: ["index.html"])
        for record in [mine, gone, local] { context.insert(record) }
        mine.message = reply
        service.pages = [
            nil: ArtifactPage(items: [RemoteArtifact(id: "a", title: "New title", visibility: .public)], nextCursor: "p2"),
            "p2": ArtifactPage(items: [RemoteArtifact(id: "b", title: "Elsewhere", visibility: .unlisted, version: 3, entryPath: "README.md")], nextCursor: nil),
        ]
        try await fetcher.refresh()
        let records = try all()
        #expect(Set(records.map(\.title)) == ["New title", "Elsewhere", "Draft"])
        #expect(mine.visibility == .public)
        let added = try #require(records.first { $0.remoteID == "b" })
        #expect(added.remoteVersion == 3 && added.kind == .markdown && added.filePaths.isEmpty && added.message == nil)
        service.pages = [nil: ArtifactPage(items: [], nextCursor: nil)]
        try await fetcher.refresh()
        #expect(Set(try all().map(\.title)) == ["New title", "Draft"], "a row seen only in the list goes with its artifact")
    }

    @Test func aLinkToTheUsersOwnArtifactReadsItsFilesOntoThePhone() async throws {
        service.read = RemoteArtifact(id: "a", title: "Chart", visibility: .private, version: 2, entryPath: "index.html",
                                      files: ["index.html", "app.js", "../escape.js", "missing.css"])
        service.fileBodies = ["index.html": Data("<h1>Hi</h1>".utf8), "app.js": Data("1".utf8)]
        guard case .record(let record) = await fetcher.open("a") else { Issue.record("not opened as a record"); return }
        #expect(record.remoteID == "a" && record.remoteVersion == 2 && record.title == "Chart" && record.visibility == .private)
        #expect(record.filePaths == ["index.html", "app.js"], "a path that climbs out or fails to load is left out")
        #expect(files.data(of: "index.html", in: record.localID) == Data("<h1>Hi</h1>".utf8))
        service.read = nil
        guard case .record(let again) = await fetcher.open("a") else { Issue.record("the copy on the phone opens"); return }
        #expect(again.localID == record.localID)
        #expect(try all().count == 1)
    }

    @Test func someoneElsesPageOpensFromItsEntryAndAnythingElseInSafari() async throws {
        service.downloaded = Data("<!doctype html><h1>Theirs</h1>".utf8)
        guard case .shared(let shared) = await fetcher.open("x") else { Issue.record("not opened as shared"); return }
        #expect(shared.entryPath == "index.html" && shared.remoteID == "x" && links.data(of: "index.html", in: shared.localID) != nil)
        #expect(try all().isEmpty, "someone else's artifact is not added to the user's list")
        service.downloaded = Data("# notes".utf8)
        guard case .browser = await fetcher.open("y") else { Issue.record("a kind the phone does not show opens in Safari"); return }
        service.downloaded = nil
        guard case .browser = await fetcher.open("z") else { Issue.record("an unreadable link opens in Safari"); return }
    }
}

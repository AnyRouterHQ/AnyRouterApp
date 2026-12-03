import Foundation
import Testing
@testable import AnyRouter

struct ArtifactsClientTests {
    /// Two rows as the endpoint returns them (keys and formats from a real list, values made up), then rows the app must
    /// survive: other kinds, ISO times, missing fields.
    private let body = ##"""
        {"data":[
         {"created_at":"2026-12-03 12:33:37","current_version":2,"data_mode":"owner","description":null,"icon":null,
          "id":"k3Vx9TqLm2Ab7Zcd","kind":"html","owner_data":false,
          "preview_url":"https://anyrouter.dev/api/v1/artifacts/raw/s/token/k3Vx9TqLm2Ab7Zcd/v2/report.html",
          "show_author":false,"title":"Weekly report","updated_at":"2026-12-03 12:37:40",
          "url":"https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd","visibility":"unlisted"},
         {"created_at":"2026-12-01 08:00:00","current_version":1,"id":"Q8wLz2Rk5NbT1Yhe","kind":"dashboard",
          "title":"  ","updated_at":"2026-12-02T09:30:00Z","visibility":"public"},
         {"created_at":"2026-11-30 10:00:00","id":"onlyCreated_-1","kind":"sheet","title":"Prices","visibility":"friends"},
         {"id":"noKindNoTitle","updated_at":"2026-11-29 10:00:00"},
         {"id":"no-date","title":"No date","updated_at":"yesterday"},
         {"id":"bad/id","title":"Slash","updated_at":"2026-11-29 10:00:00"},
         {"id":"","title":"Empty id","updated_at":"2026-11-29 10:00:00"},
         {"title":"No id","updated_at":"2026-11-29 10:00:00"}],
         "next_cursor":"MjAyNi0xMi0wMiAxNzo0OToyN3xSSkdq"}
        """##

    private func client(_ api: StubbedAPI) -> ArtifactsClient { ArtifactsClient(config: api.config, session: api.session) }

    private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)))
    }

    @Test func aRowBecomesAnArtifactWithTheServersTimeReadAsUTC() throws {
        let page = try ArtifactsClient.parse(Data(body.utf8))
        let updated = try utc(2026, 12, 3, 12, 37, 40)
        #expect(page.items.first == RemoteArtifact(
            id: "k3Vx9TqLm2Ab7Zcd", title: "Weekly report", kind: .page, visibility: .unlisted, updatedAt: updated))
        #expect(page.nextCursor == "MjAyNi0xMi0wMiAxNzo0OToyN3xSSkdq")
    }

    /// The list must not lose an artifact over a field the app can do without, and must not offer a link it cannot trust.
    @Test func aRowKeepsWhatItCanAndARowWithoutAnIdOrATimeIsLeftOut() throws {
        let items = try ArtifactsClient.parse(Data(body.utf8)).items
        #expect(items.map(\.id) == ["k3Vx9TqLm2Ab7Zcd", "Q8wLz2Rk5NbT1Yhe", "onlyCreated_-1", "noKindNoTitle"])
        let dashboard = items[1]
        #expect(dashboard.kind == nil && dashboard.title == "Untitled" && dashboard.visibility == .public)
        let isoTime = try utc(2026, 12, 2, 9, 30, 0)
        #expect(dashboard.updatedAt == isoTime, "an ISO 8601 time reads too")
        let sheet = items[2]
        let created = try utc(2026, 11, 30, 10, 0, 0)
        #expect(sheet.kind == .sheet && sheet.updatedAt == created, "created_at stands in for a missing updated_at")
        #expect(sheet.visibility == .private, "an unknown visibility is never shared")
        #expect(items[3].kind == nil && items[3].title == "Untitled" && items[3].visibility == .private)
    }

    @Test func theServersKindWordsMapToTheAppsKinds() {
        let pairs: [(String, ArtifactKind?)] = [
            ("html", .page), ("doc", .document), ("mermaid", .diagram), ("svg", .image), ("slides", .slides), ("sheet", .sheet),
            ("whiteboard", .whiteboard), ("react", .react), ("motion", .motion), ("markdown", .markdown), ("code", .code),
            ("dashboard", nil),
        ]
        for (word, kind) in pairs { #expect(ArtifactsClient.kind(word) == kind, "\(word)") }
        #expect(ArtifactsClient.kind(nil) == nil)
    }

    @Test func aBodyWithoutADataListIsAFailureNotAnEmptyAnswer() throws {
        let empty = try ArtifactsClient.parse(Data(##"{"data":[],"next_cursor":null}"##.utf8))
        #expect(empty == ArtifactsClient.Page(items: [], nextCursor: nil))
        #expect(try ArtifactsClient.parse(Data(##"{"data":[],"next_cursor":""}"##.utf8)).nextCursor == nil)
        for text in ["", "not json", "[]", ##"{"items":[]}"##, ##"{"data":"none"}"##] {
            #expect(throws: AnyRouterError.badResponse) { try ArtifactsClient.parse(Data(text.utf8)) }
        }
    }

    @Test func listSendsTheKeyAndFollowsTheCursorToTheLastPage() async throws {
        let first = body
        let last = ##"{"data":[{"id":"lastOne","title":"Last","kind":"doc","visibility":"private","updated_at":"2026-11-01 00:00:00"}],"next_cursor":null}"##
        let api = StubbedAPI { request in
            let ok = request.url?.path == "/api/v1/artifacts" && request.httpMethod == "GET"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer key-1"
                && request.value(forHTTPHeaderField: "X-AnyRouter-Source") == "ios-app"
            let query = request.url?.query ?? ""
            guard ok, query.contains("limit=100") else { return StubRegistry.Reply(status: 400) }
            return StubRegistry.Reply(body: Data((query.contains("cursor=MjAyNi0xMi0wMiAxNzo0OToyN3xSSkdq") ? last : first).utf8))
        }
        let items = try await client(api).list(tokens: FakeTokens("key-1"))
        #expect(items.map(\.id) == ["k3Vx9TqLm2Ab7Zcd", "Q8wLz2Rk5NbT1Yhe", "onlyCreated_-1", "noKindNoTitle", "lastOne"])
        #expect(items.last?.kind == .document)
    }

    /// A server that always hands back a cursor must not keep the app asking forever.
    @Test func aCursorThatNeverEndsStopsAtThePageLimit() async throws {
        let page = ##"{"data":[{"id":"again","title":"Again","updated_at":"2026-11-01 00:00:00"}],"next_cursor":"more"}"##
        let api = StubbedAPI { _ in StubRegistry.Reply(body: Data(page.utf8)) }
        let items = try await client(api).list(tokens: FakeTokens("key-1"))
        #expect(items.count == ArtifactsClient.maxPages)
    }

    @Test func aRefusedSignInIsAMessageAndNeverSignsTheUserOut() async throws {
        for status in [401, 403] {
            let api = StubbedAPI { _ in StubRegistry.Reply(status: status, body: Data(##"{"error":{"message":"nope"}}"##.utf8)) }
            let tokens = FakeTokens("key-1")
            await #expect(throws: AnyRouterError.http(status: status, message: ArtifactsClient.refusedText)) {
                try await client(api).list(tokens: tokens)
            }
            #expect(tokens.clearCount == 0 && tokens.token() == "key-1")
        }
    }

    @Test func aServerErrorKeepsItsOwnMessage() async {
        let api = StubbedAPI { _ in StubRegistry.Reply(status: 500, body: Data(##"{"error":{"message":"Artifact store is down"}}"##.utf8)) }
        await #expect(throws: AnyRouterError.http(status: 500, message: "Artifact store is down")) {
            try await client(api).list(tokens: FakeTokens("key-1"))
        }
    }

    @Test func noKeyMeansSignedOutAndNoRequest() async {
        let api = StubbedAPI { _ in Issue.record("no request without a key"); return StubRegistry.Reply(status: 500) }
        await #expect(throws: AnyRouterError.signedOut) { try await client(api).list(tokens: FakeTokens(nil)) }
    }

    private let upload = ArtifactUpload(title: "Notes", entryPath: "notes.md", files: ["notes.md": "# Hi", "data.json": "{}"])

    private func sentBody(_ request: URLRequest) -> Data {
        var body = Data()
        guard let stream = request.httpBodyStream else { return body }
        stream.open()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            body.append(buffer, count: read)
        }
        stream.close()
        return body
    }

    /// The app has no way to ask for anything but a private page: the body says so whatever the caller holds.
    @Test func aPublishBodyCarriesEveryFileAndIsAlwaysPrivate() throws {
        let body = try #require(String(data: ArtifactsClient.publishBody(upload), encoding: .utf8))
        #expect(body == ##"{"entry_path":"notes.md","files":{"data.json":{"content":"{}"},"notes.md":{"content":"# Hi"}},"title":"Notes","visibility":"private"}"##)
    }

    @Test func publishPostsTheFilesWithTheKeyAndReadsTheIDAndVersion() async throws {
        let expected = try ArtifactsClient.publishBody(upload)
        let api = StubbedAPI { request in
            let ok = request.url?.path == "/api/v1/artifacts" && request.httpMethod == "POST"
                && request.value(forHTTPHeaderField: "Authorization") == "Bearer key-1"
                && request.value(forHTTPHeaderField: "Content-Type") == "application/json"
                && sentBody(request) == expected
            guard ok else { return StubRegistry.Reply(status: 400) }
            let answer = ##"{"id":"k3Vx9TqLm2Ab7Zcd","version":1,"url":"https://anyrouter.dev/a/k3Vx9TqLm2Ab7Zcd","visibility":"private"}"##
            return StubRegistry.Reply(status: 201, body: Data(answer.utf8))
        }
        let published = try await client(api).publish(upload, tokens: FakeTokens("key-1"))
        #expect(published == PublishedArtifact(id: "k3Vx9TqLm2Ab7Zcd", version: 1, visibility: .private))
    }

    /// Without the id and the version the device could not point at its page, so the answer is a failure.
    @Test func aPublishAnswerNeedsAnIDAndAWholeVersion() throws {
        let unknown = try ArtifactsClient.parsePublished(Data(##"{"id":"abc_-1","version":3,"visibility":"friends"}"##.utf8))
        #expect(unknown == PublishedArtifact(id: "abc_-1", version: 3, visibility: .private), "an unknown visibility is never shared")
        let unlisted = try ArtifactsClient.parsePublished(Data(##"{"id":"abc","version":2,"visibility":"unlisted"}"##.utf8))
        #expect(unlisted.visibility == .unlisted)
        #expect(try ArtifactsClient.parsePublished(Data(##"{"id":"abc","version":2}"##.utf8)).visibility == .private)
        let bad = ["", "[]", ##"{"version":1}"##, ##"{"id":"","version":1}"##, ##"{"id":"a/b","version":1}"##, ##"{"id":"abc"}"##,
                   ##"{"id":"abc","version":1.5}"##, ##"{"id":"abc","version":"1"}"##]
        for text in bad {
            #expect(throws: AnyRouterError.badResponse, "\(text)") { try ArtifactsClient.parsePublished(Data(text.utf8)) }
        }
    }

    @Test func aRefusedPublishKeepsTheServersReasonAndTheSignIn() async {
        let tokens = FakeTokens("key-1")
        let quota = StubbedAPI { _ in StubRegistry.Reply(status: 413, body: Data(##"{"error":{"code":"inline_too_large","message":"Too large"}}"##.utf8)) }
        await #expect(throws: AnyRouterError.http(status: 413, message: "Too large")) { try await client(quota).publish(upload, tokens: tokens) }
        let refused = StubbedAPI { _ in StubRegistry.Reply(status: 401) }
        await #expect(throws: AnyRouterError.http(status: 401, message: ArtifactsClient.refusedText)) {
            try await client(refused).publish(upload, tokens: tokens)
        }
        #expect(tokens.clearCount == 0)
        let none = StubbedAPI { _ in Issue.record("no request without a key"); return StubRegistry.Reply(status: 500) }
        await #expect(throws: AnyRouterError.signedOut) { try await client(none).publish(upload, tokens: FakeTokens(nil)) }
    }

    @Test func theDefaultClientTalksToAnyRouter() {
        #expect(ArtifactsClient().config.baseURL == AnyRouterConfig.standard.baseURL)
    }
}

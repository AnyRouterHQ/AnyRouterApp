import Foundation
import Testing
@testable import AnyRouter

private final class FakePhotos: PhotoLibrarySearching, @unchecked Sendable {
    private let lock = NSLock()
    private var queries: [PhotoQuery] = []
    private let answer: Result<PhotoSearchResult, any Error>

    init(_ answer: Result<PhotoSearchResult, any Error>) { self.answer = answer }
    convenience init(_ hits: [PhotoHit] = [], total: Int? = nil) {
        self.init(.success(PhotoSearchResult(hits: hits, total: total ?? hits.count)))
    }

    var asked: [PhotoQuery] { lock.withLock { queries } }

    func search(_ query: PhotoQuery) async throws -> PhotoSearchResult {
        lock.withLock { queries.append(query) }
        return try answer.get()
    }
}

private struct LibraryDown: LocalizedError {
    var errorDescription: String? { "The library is busy." }
}

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private func hit(_ date: String, _ kind: PhotoQuery.Kind = .photo, size: (Int, Int) = (4032, 3024), seconds: Double = 0, favorite: Bool = false) -> PhotoHit {
    PhotoHit(date: instant(date), kind: kind, width: size.0, height: size.1, duration: seconds, isFavorite: favorite)
}

private struct Phone {
    let library: FakePhotos
    let card: FakeCard
    let system: FakeDeviceSystem

    init(_ library: FakePhotos = FakePhotos(), card: FakeCard = FakeCard(.allowOnce), system: FakeDeviceSystem = FakeDeviceSystem(.granted)) {
        self.library = library
        self.card = card
        self.system = system
    }

    func call(_ arguments: String = "{}") async -> ToolResult {
        let tool = FindPhotosTool(library: library, timeZone: TimeZone(identifier: "UTC")!)
        let host = AgentToolHost(builtIns: [tool], search: nil, mcp: nil, approver: card, permissions: DevicePermissionBroker(system: system))
        return await host.execute(ToolCall(id: "c1", name: "find_photos", argumentsJSON: arguments))
    }
}

/// Device tools D4: "find my screenshots from November" reads the library's details behind the iOS photo permission,
/// and the model never gets a picture.
struct FindPhotosToolTests {
    @Test func theModelReadsDatesSizesAndKindsNewestFirst() async {
        let phone = Phone(FakePhotos([
            hit("2026-11-28T14:03:00Z"),
            hit("2026-11-27T09:00:00Z", .video, size: (1920, 1080), seconds: 12.4, favorite: true),
        ]))
        let result = await phone.call()
        #expect(result == ToolResult(
            callID: "c1", name: "find_photos",
            text: """
            Found 2 matches, newest first:
            - Sat 28 Nov 2026 14:03, photo, 4032 x 3024
            - Fri 27 Nov 2026 09:00, video, 1920 x 1080, 12 s, favorite
            Only details are listed: this tool cannot see what a picture shows.
            """,
            isError: false))
    }

    @Test func aLongListSaysHowManyMatchedAndAPhotoWithNoDateIsNamed() async {
        let many = await Phone(FakePhotos([hit("2026-11-28T14:03:00Z")], total: 40)).call()
        #expect(many.text.hasPrefix("Found 40 matches, showing the newest 1:\n"))
        let undated = PhotoHit(date: nil, kind: .live, width: 3, height: 4, duration: 0, isFavorite: false)
        let one = await Phone(FakePhotos([undated])).call()
        #expect(one.text.hasPrefix("Found 1 match, newest first:\n- undated, live, 3 x 4\n"))
        let none = await Phone(FakePhotos()).call()
        #expect(none == ToolResult(callID: "c1", name: "find_photos", text: "No photos or videos match.", isError: false))
    }

    @Test func theArgumentsBecomeOneQueryOnThePhonesCalendar() async {
        let phone = Phone()
        _ = await phone.call(#"{"from":"2026-11-01","to":"2026-11-30","kind":"Screenshot","favorites":true,"limit":99}"#)
        _ = await phone.call(#"{"from":"2026-11-28","to":"2026-11-28","limit":0}"#)
        _ = await phone.call()
        _ = await phone.call(#"{"limit":1e30}"#)
        #expect(phone.library.asked.last?.limit == 25, "a huge limit is cut, not a crash")
        #expect(phone.library.asked.dropLast() == [
            PhotoQuery(from: instant("2026-11-01T00:00:00Z"), before: instant("2026-12-01T00:00:00Z"), kind: .screenshot, favoritesOnly: true, limit: 25),
            PhotoQuery(from: instant("2026-11-28T00:00:00Z"), before: instant("2026-11-29T00:00:00Z"), kind: nil, favoritesOnly: false, limit: 1),
            PhotoQuery(),
        ])
    }

    @Test func aDayStartsOnThePhonesClockNotUTC() async {
        let library = FakePhotos()
        let host = AgentToolHost(
            builtIns: [FindPhotosTool(library: library, timeZone: TimeZone(identifier: "Asia/Tokyo")!)], search: nil, mcp: nil,
            approver: FakeCard(.allowOnce), permissions: DevicePermissionBroker(system: FakeDeviceSystem(.granted)))
        _ = await host.execute(ToolCall(id: "c1", name: "find_photos", argumentsJSON: #"{"from":"2026-11-28"}"#))
        #expect(library.asked.first?.from == instant("2026-11-27T15:00:00Z"), "midnight in Tokyo is 15:00 the day before in UTC")
    }

    @Test func aBadArgumentIsASentenceAndTheLibraryIsNotAsked() async {
        let cases: [(String, String)] = [
            (#"{"from":"soon"}"#, "Could not read the date “soon”. Give it as YYYY-MM-DD."),
            (#"{"to":"2026-02-30"}"#, "Could not read the date “2026-02-30”. Give it as YYYY-MM-DD."),
            (#"{"from":"2026-12-01","to":"2026-11-01"}"#, "The \"from\" day is after the \"to\" day."),
            (#"{"kind":"gif"}"#, "Unknown kind “gif”. Use photo, video, screenshot, live or panorama."),
        ]
        for (arguments, sentence) in cases {
            let phone = Phone()
            let result = await phone.call(arguments)
            #expect(result.isError && result.text == sentence, "\(arguments)")
            #expect(phone.library.asked.isEmpty)
        }
    }

    @Test func aLibraryThatFailsIsASentence() async {
        let result = await Phone(FakePhotos(.failure(LibraryDown()))).call()
        #expect(result.isError && result.text == "The photo library did not answer: The library is busy.")
    }

    @Test func theFirstUseShowsOneCardThenTheSystemPrompt() async {
        let phone = Phone(FakePhotos([hit("2026-11-28T14:03:00Z")]), system: FakeDeviceSystem(.notDetermined))
        let result = await phone.call()
        #expect(!result.isError)
        #expect(phone.card.requests.map(\.reason) == ["AnyRouter wants to use your photos to answer this."])
        #expect(phone.system.requests == 1 && phone.library.asked.count == 1)

        let later = Phone(FakePhotos(), system: FakeDeviceSystem(.granted))
        _ = await later.call()
        #expect(later.card.requests.isEmpty && later.system.requests == 0, "granted access asks nothing")
    }

    @Test func aRefusedCardOrARefusedSystemKeepsTheLibraryClosed() async {
        let declined = Phone(card: FakeCard(.deny), system: FakeDeviceSystem(.notDetermined))
        let no = await declined.call()
        #expect(no.isError && declined.system.requests == 0 && declined.library.asked.isEmpty)

        let off = Phone(system: FakeDeviceSystem(.denied))
        let result = await off.call()
        #expect(result.isError && result.display == .openSettings)
        #expect(result.text == "AnyRouter is not allowed to use your photos. The user can change this in Settings.")
        #expect(off.card.requests.isEmpty && off.library.asked.isEmpty)
    }
}

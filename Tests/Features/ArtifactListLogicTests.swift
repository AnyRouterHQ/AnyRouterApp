import Foundation
import Testing
@testable import AnyRouter

/// The Artifacts list: a published device artifact is one row, the newest row leads, search and sections split the rows,
/// and each row says who can open it. A row that showed twice, or a private link offered for sharing, is a bug a user sees.
struct ArtifactListLogicTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    private let deviceID = UUID()
    private let publishedID = UUID()

    private func record(_ id: UUID, _ title: String, entry: String = "index.html", age: TimeInterval, remoteID: String? = nil,
                        visibility: ArtifactVisibility? = nil) -> ArtifactRecord {
        let record = ArtifactRecord(localID: id, title: title, entryPath: entry, filePaths: [entry], createdAt: base.addingTimeInterval(-age))
        record.remoteID = remoteID
        record.visibility = visibility
        return record
    }

    private func remote(_ id: String, _ title: String, kind: ArtifactKind? = .page, visibility: ArtifactVisibility = .private,
                        age: TimeInterval) -> RemoteArtifact {
        RemoteArtifact(id: id, title: title, kind: kind, visibility: visibility, updatedAt: base.addingTimeInterval(-age))
    }

    private func item(_ origin: ArtifactListItem.Origin, visibility: ArtifactVisibility? = nil, title: String = "Chart") -> ArtifactListItem {
        ArtifactListItem(origin: origin, title: title, kind: .page, updatedAt: base, visibility: visibility)
    }

    @Test func aPublishedDeviceArtifactIsOneRowJoinedByItsAnyRouterID() {
        let local = [
            record(deviceID, "Notes", entry: "notes.md", age: 300),
            record(publishedID, "Trip plan", age: 200, remoteID: "trip01", visibility: .private),
        ]
        let published = [
            remote("trip01", "Trip plan (web title)", visibility: .unlisted, age: 100),
            remote("sheet02", "Prices", kind: .sheet, visibility: .public, age: 400),
        ]
        let items = ArtifactListLogic.items(local: local, remote: published)
        #expect(items.map(\.origin) == [.both(local: publishedID, remote: "trip01"), .local(deviceID), .remote("sheet02")])
        let both = items[0]
        #expect(both.title == "Trip plan", "the device has the files, so its title shows")
        #expect(both.visibility == .unlisted, "AnyRouter knows who can open it now")
        #expect(both.updatedAt == base.addingTimeInterval(-100), "the later of the two dates")
        #expect(both.kind == .page && both.url?.absoluteString == "https://anyrouter.dev/a/trip01")
        #expect(items[1].kind == .markdown && items[1].visibility == nil && items[1].url == nil)
        #expect(items[2].kind == .sheet && items[2].visibility == .public)
    }

    @Test func withoutThePublishedListADeviceArtifactKeepsItsOwnDateAndVisibility() {
        let items = ArtifactListLogic.items(local: [record(publishedID, "Trip plan", age: 200, remoteID: "trip01", visibility: .public)], remote: [])
        #expect(items == [ArtifactListItem(
            origin: .both(local: publishedID, remote: "trip01"), title: "Trip plan", kind: .page,
            updatedAt: base.addingTimeInterval(-200), visibility: .public)])
        let newerOnDevice = ArtifactListLogic.items(
            local: [record(publishedID, "Trip plan", age: 50, remoteID: "trip01")], remote: [remote("trip01", "Trip plan", age: 100)])
        #expect(newerOnDevice.first?.updatedAt == base.addingTimeInterval(-50))
    }

    private func step(_ name: String, _ text: String?, isError: Bool = false) -> ToolStep {
        let call = ToolCall(id: UUID().uuidString, name: name, argumentsJSON: "{}")
        return ToolStep(call: call, result: text.map { ToolResult(callID: call.id, name: name, text: $0, isError: isError) })
    }

    /// A reply shows a card for what it made or changed, once each. A card for a call that failed would open nothing.
    @Test func aReplyGetsOneCardPerArtifactItMadeOrChanged() {
        let made = ArtifactToolLogic.reply(id: deviceID, title: "Notes", kind: .markdown, files: 1, revision: 1)
        let changed = ArtifactToolLogic.reply(id: deviceID, title: "Notes", kind: .markdown, files: 1, revision: 2)
        let other = ArtifactToolLogic.reply(id: publishedID, title: "Trip plan", kind: .page, files: 2, revision: 4)
        let steps = [
            step("web_search", made),
            step(ArtifactToolLogic.updateName, other),
            step(ArtifactToolLogic.createName, made),
            step(ArtifactToolLogic.updateName, changed),
            step(ArtifactToolLogic.createName, nil),
            step(ArtifactToolLogic.createName, made.replacingOccurrences(of: deviceID.uuidString, with: UUID().uuidString), isError: true),
            step(ArtifactToolLogic.updateName, "No artifact has the id \(UUID().uuidString)."),
        ]
        #expect(ArtifactListLogic.cardIDs(steps) == [publishedID, deviceID])
        #expect(ArtifactListLogic.cardIDs([]).isEmpty)
    }

    @Test func aCardShowsTheDeviceArtifactAsTheListDoes() {
        let notes = ArtifactListLogic.item(record(deviceID, "Notes", entry: "notes.md", age: 300))
        #expect(notes.origin == .local(deviceID) && ArtifactListLogic.subtitle(notes) == "Markdown · Not published")
        let published = ArtifactListLogic.item(record(publishedID, "Trip plan", age: 200, remoteID: "trip01", visibility: .private))
        #expect(published.origin == .both(local: publishedID, remote: "trip01") && ArtifactListLogic.subtitle(published) == "Page · Private")
    }

    @Test func everyRowHasItsOwnIDEvenWhenTheListsRepeat() {
        let local = [record(deviceID, "Copy A", age: 10, remoteID: "same"), record(publishedID, "Copy B", age: 20, remoteID: "same")]
        let published = [remote("same", "Same", age: 5), remote("twice", "Twice", age: 30), remote("twice", "Twice again", age: 40)]
        let items = ArtifactListLogic.items(local: local, remote: published)
        #expect(Set(items.map(\.id)).count == items.count)
        #expect(items.map(\.id) == [deviceID.uuidString, publishedID.uuidString, "twice"])
        #expect(items.last?.title == "Twice")
    }

    @Test func rowsWithTheSameDateSortByTitleThenID() {
        let published = [remote("b", "Beta", age: 0), remote("z", "Alpha", age: 0), remote("a", "Alpha", age: 0)]
        #expect(ArtifactListLogic.items(local: [], remote: published).map(\.id) == ["a", "z", "b"])
    }

    @Test func thePublishedListCountsOnlyWhenSignedInAndLoaded() {
        let published = [remote("a", "Alpha", age: 0)]
        #expect(ArtifactListLogic.remoteItems(signedIn: true, state: .loaded(published)) == published)
        #expect(ArtifactListLogic.remoteItems(signedIn: false, state: .loaded(published)).isEmpty, "signing out hides it at once")
        #expect(ArtifactListLogic.remoteItems(signedIn: true, state: .loading).isEmpty)
        #expect(ArtifactListLogic.remoteItems(signedIn: true, state: .failed("down")).isEmpty)
    }

    @Test func sectionsSplitByWhereTheFilesAreAndSearchReadsTheTitle() {
        let items = [
            item(.local(deviceID), title: "Café menu"), item(.both(local: publishedID, remote: "r1"), title: "Trip plan"),
            item(.remote("r2"), title: "Cafe prices"),
        ]
        let all = ArtifactListLogic.sections(items, query: "  ")
        #expect(all.onDevice.map(\.title) == ["Café menu", "Trip plan"] && all.onAnyRouter.map(\.title) == ["Cafe prices"])
        let found = ArtifactListLogic.sections(items, query: " cafe ")
        #expect(found.onDevice.map(\.title) == ["Café menu"] && found.onAnyRouter.map(\.title) == ["Cafe prices"])
        let none = ArtifactListLogic.sections(items, query: "zebra")
        #expect(none == ArtifactListLogic.Sections(onDevice: [], onAnyRouter: []))
    }

    @Test func theNoteSaysWhyThePublishedRowsAreMissing() {
        let loaded = ArtifactListLogic.RemoteState.loaded([remote("a", "Alpha", age: 0)])
        #expect(ArtifactListLogic.note(signedIn: false, online: true, state: loaded) == .signIn)
        #expect(ArtifactListLogic.note(signedIn: false, online: false, state: .loading) == .signIn)
        #expect(ArtifactListLogic.note(signedIn: true, online: true, state: .loading) == .loading)
        #expect(ArtifactListLogic.note(signedIn: true, online: false, state: .loading) == .offline)
        #expect(ArtifactListLogic.note(signedIn: true, online: true, state: .failed("down")) == .failed("down"))
        #expect(ArtifactListLogic.note(signedIn: true, online: false, state: .failed("down")) == .offline)
        #expect(ArtifactListLogic.note(signedIn: true, online: true, state: .loaded([])) == .empty)
        #expect(ArtifactListLogic.note(signedIn: true, online: false, state: loaded) == nil, "a loaded list stays offline")
    }

    @Test func everyKindHasANameAndASymbol() {
        let kinds: [ArtifactKind?] = ArtifactKind.allCases.map(Optional.some) + [nil]
        #expect(Set(kinds.map(ArtifactListLogic.kindName)).count == kinds.count)
        #expect(Set(kinds.map(ArtifactListLogic.symbol)).count == kinds.count)
        #expect(ArtifactListLogic.kindName(.page) == "Page" && ArtifactListLogic.kindName(nil) == "Artifact")
        #expect(ArtifactListLogic.symbol(.sheet) == "tablecells")
    }

    @Test func theSecondLineSaysTheKindAndWhoCanOpenIt() {
        #expect(ArtifactListLogic.subtitle(item(.local(deviceID))) == "Page · Not published")
        #expect(ArtifactListLogic.subtitle(item(.both(local: deviceID, remote: "r1"))) == "Page · Published")
        #expect(ArtifactListLogic.visibilityName(item(.remote("r1"), visibility: .private)) == "Private")
        #expect(ArtifactListLogic.visibilityName(item(.remote("r1"), visibility: .unlisted)) == "Unlisted")
        #expect(ArtifactListLogic.visibilityName(item(.remote("r1"), visibility: .public)) == "Public")
    }

    @Test func onlyAnUnlistedOrPublicArtifactHasALinkToShare() {
        let link = URL(string: "https://anyrouter.dev/a/r1")
        #expect(ArtifactListLogic.shareURL(item(.remote("r1"), visibility: .unlisted)) == link)
        #expect(ArtifactListLogic.shareURL(item(.both(local: deviceID, remote: "r1"), visibility: .public)) == link)
        #expect(ArtifactListLogic.shareURL(item(.remote("r1"), visibility: .private)) == nil)
        #expect(ArtifactListLogic.shareURL(item(.both(local: deviceID, remote: "r1"))) == nil)
        #expect(ArtifactListLogic.shareURL(item(.local(deviceID))) == nil)
    }

    @Test func theSwipeDeletesADeviceArtifactAndOnlyRemovesAPublishedOnesCopy() {
        #expect(ArtifactListLogic.deleteTitle(item(.local(deviceID))) == "Delete")
        #expect(ArtifactListLogic.deleteTitle(item(.both(local: deviceID, remote: "r1"))) == "Remove")
        #expect(ArtifactListLogic.deleteTitle(item(.remote("r1"))) == nil)
        #expect(item(.remote("r1")).localID == nil && item(.remote("r1")).id == "r1" && item(.local(deviceID)).remoteID == nil)
    }

    @Test func theDeviceDrawsPagesAndMarkdownAndShowsTheSourceOfTheRest() {
        #expect(ArtifactKind.allCases.filter { ArtifactListLogic.preview($0) == .web } == [.page, .image])
        #expect(ArtifactKind.allCases.filter { ArtifactListLogic.preview($0) == .markdown } == [.markdown, .slides, .document])
        #expect(ArtifactKind.allCases.filter { ArtifactListLogic.preview($0) == .source }.count == 7)
    }
}

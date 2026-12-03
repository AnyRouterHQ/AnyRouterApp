import Foundation

/// One row of the Artifacts list: an artifact on this device, one on AnyRouter, or the same one in both places.
struct ArtifactListItem: Identifiable, Hashable, Sendable {
    /// Where it is. `both` is a device artifact that was published; its AnyRouter id joins the two into one row.
    enum Origin: Hashable, Sendable {
        case local(UUID)
        case remote(String)
        case both(local: UUID, remote: String)
    }

    let origin: Origin
    let title: String
    /// Nil for a kind the app has no name for.
    let kind: ArtifactKind?
    let updatedAt: Date
    /// Nil until it is published.
    let visibility: ArtifactVisibility?

    var localID: UUID? {
        switch origin {
        case .local(let id), .both(let id, _): id
        case .remote: nil
        }
    }

    var remoteID: String? {
        switch origin {
        case .remote(let id), .both(_, let id): id
        case .local: nil
        }
    }

    /// The device id when there is one: two device artifacts never share it, even if both carry one AnyRouter id.
    var id: String {
        switch origin {
        case .local(let id), .both(let id, _): id.uuidString
        case .remote(let id): id
        }
    }

    /// Its page on AnyRouter, once published.
    var url: URL? { remoteID.map(ArtifactListLogic.pageURL) }
}

/// The Artifacts list: which rows, in what order and section, and what each says. No SwiftData query and no network here.
enum ArtifactListLogic {
    /// What the app knows of the user's artifacts on AnyRouter.
    enum RemoteState: Equatable, Sendable {
        case loading
        case loaded([RemoteArtifact])
        case failed(String)
    }

    /// The one line the AnyRouter section shows in place of rows, or under them.
    enum RemoteNote: Equatable, Sendable {
        case signIn, offline, loading, empty
        case failed(String)
    }

    struct Sections: Equatable, Sendable {
        var onDevice: [ArtifactListItem]
        var onAnyRouter: [ArtifactListItem]
    }

    /// How the viewer shows a device artifact's entry file.
    enum Preview: Equatable, Sendable { case web, markdown, source }

    static func pageURL(remoteID: String) -> URL {
        AnyRouterConfig.standard.origin.appending(path: "a").appending(path: remoteID)
    }

    /// The published artifacts to merge: none while signed out or before the list has come.
    static func remoteItems(signedIn: Bool, state: RemoteState) -> [RemoteArtifact] {
        if signedIn, case .loaded(let items) = state { return items }
        return []
    }

    /// One row per artifact, newest first. A device artifact with an AnyRouter id takes the title and files it has on the
    /// device, the visibility AnyRouter reports and the later of the two dates; the published list adds only the rows
    /// no device artifact claims.
    static func items(local: [ArtifactRecord], remote: [RemoteArtifact]) -> [ArtifactListItem] {
        let published = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var claimed = Set<String>()
        var rows = local.map { record -> ArtifactListItem in
            guard let remoteID = record.remoteID else {
                return ArtifactListItem(
                    origin: .local(record.localID), title: record.title, kind: record.kind, updatedAt: record.updatedAt, visibility: nil)
            }
            claimed.insert(remoteID)
            let twin = published[remoteID]
            return ArtifactListItem(
                origin: .both(local: record.localID, remote: remoteID), title: record.title, kind: record.kind,
                updatedAt: later(record.updatedAt, twin?.updatedAt), visibility: twin.map(\.visibility) ?? record.visibility)
        }
        var seen = Set<String>()
        for artifact in remote where !claimed.contains(artifact.id) && seen.insert(artifact.id).inserted {
            rows.append(ArtifactListItem(
                origin: .remote(artifact.id), title: artifact.title, kind: artifact.kind, updatedAt: artifact.updatedAt,
                visibility: artifact.visibility))
        }
        return rows.sorted { ($0.updatedAt, $1.title, $1.id) > ($1.updatedAt, $0.title, $0.id) }
    }

    private static func later(_ date: Date, _ other: Date?) -> Date {
        guard let other else { return date }
        return max(date, other)
    }

    /// The rows whose title holds `query` (all of them for a blank one), split by where the files are.
    static func sections(_ items: [ArtifactListItem], query: String) -> Sections {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = words.isEmpty ? items : items.filter { $0.title.localizedStandardContains(words) }
        return Sections(onDevice: shown.filter { $0.localID != nil }, onAnyRouter: shown.filter { $0.localID == nil })
    }

    /// Signed out comes first: nothing else is true of a list the app may not ask for. Offline hides a failure and a
    /// wait, because no connection is their cause. A loaded list keeps its rows offline and says nothing.
    static func note(signedIn: Bool, online: Bool, state: RemoteState) -> RemoteNote? {
        guard signedIn else { return .signIn }
        switch state {
        case .loaded(let items): return items.isEmpty ? .empty : nil
        case .loading: return online ? .loading : .offline
        case .failed(let message): return online ? .failed(message) : .offline
        }
    }

    // MARK: What a row says

    static func kindName(_ kind: ArtifactKind?) -> String {
        switch kind {
        case .page: "Page"
        case .markdown: "Markdown"
        case .slides: "Slides"
        case .document: "Document"
        case .image: "Image"
        case .diagram: "Diagram"
        case .react: "React"
        case .sheet: "Sheet"
        case .whiteboard: "Whiteboard"
        case .design: "Design board"
        case .motion: "Animation"
        case .code: "Code"
        case nil: "Artifact"
        }
    }

    static func symbol(_ kind: ArtifactKind?) -> String {
        switch kind {
        case .page: "globe"
        case .markdown: "doc.text"
        case .slides: "rectangle.on.rectangle"
        case .document: "doc.richtext"
        case .image: "photo"
        case .diagram: "point.3.connected.trianglepath.dotted"
        case .react: "atom"
        case .sheet: "tablecells"
        case .whiteboard: "rectangle.and.pencil.and.ellipsis"
        case .design: "square.on.square.dashed"
        case .motion: "play.rectangle"
        case .code: "chevron.left.forwardslash.chevron.right"
        case nil: "shippingbox"
        }
    }

    /// Who can open it, in a word. A published artifact whose visibility the app has not seen yet says "Published".
    static func visibilityName(_ item: ArtifactListItem) -> String {
        switch (item.visibility, item.remoteID) {
        case (.private?, _): "Private"
        case (.unlisted?, _): "Unlisted"
        case (.public?, _): "Public"
        case (nil, .some): "Published"
        case (nil, nil): "Not published"
        }
    }

    /// The row's second line, before the date: "Page · Unlisted".
    static func subtitle(_ item: ArtifactListItem) -> String {
        "\(kindName(item.kind)) · \(visibilityName(item))"
    }

    /// The link to hand to someone else, or nil: a private page opens only for its owner.
    static func shareURL(_ item: ArtifactListItem) -> URL? {
        item.visibility == .unlisted || item.visibility == .public ? item.url : nil
    }

    /// The swipe that removes the device's files: "Delete" ends an unpublished artifact, "Remove" leaves the published page.
    static func deleteTitle(_ item: ArtifactListItem) -> String? {
        switch item.origin {
        case .local: "Delete"
        case .both: "Remove"
        case .remote: nil
        }
    }

    /// A page and an SVG draw in a web view, the Markdown kinds as formatted text. Every other kind needs AnyRouter's
    /// viewer to draw it, so the device shows its source.
    static func preview(_ kind: ArtifactKind) -> Preview {
        switch kind {
        case .page, .image: .web
        case .markdown, .document, .slides: .markdown
        case .diagram, .react, .sheet, .whiteboard, .design, .motion, .code: .source
        }
    }
}

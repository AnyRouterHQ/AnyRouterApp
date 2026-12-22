import Foundation

struct ArtifactListItem: Identifiable, Hashable, Sendable {
    enum Origin: Hashable, Sendable {
        case local(UUID)
        case remote(String)
        case both(local: UUID, remote: String)
    }

    let origin: Origin
    let title: String
    let kind: ArtifactKind?
    let updatedAt: Date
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

    var url: URL? { remoteID.map(ArtifactListLogic.pageURL) }
}

enum ArtifactListLogic {
    enum RemoteState: Equatable, Sendable {
        case loading
        case loaded([RemoteArtifact])
        case failed(String)
    }

    enum RemoteNote: Equatable, Sendable {
        case signIn, offline, loading, empty
        case failed(String)
    }

    struct Sections: Equatable, Sendable {
        var onDevice: [ArtifactListItem]
        var onAnyRouter: [ArtifactListItem]
    }

    enum Preview: Equatable, Sendable { case web, markdown, table, source, anyRouter }

    static func pageURL(remoteID: String) -> URL {
        AnyRouterConfig.standard.origin.appending(path: "a").appending(path: remoteID)
    }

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
            guard let remoteID = record.remoteID else { return item(record) }
            claimed.insert(remoteID)
            return item(record, twin: published[remoteID])
        }
        var seen = Set<String>()
        for artifact in remote where !claimed.contains(artifact.id) && seen.insert(artifact.id).inserted {
            rows.append(ArtifactListItem(
                origin: .remote(artifact.id), title: artifact.title, kind: artifact.kind, updatedAt: artifact.updatedAt,
                visibility: artifact.visibility))
        }
        return rows.sorted { ($0.updatedAt, $1.title, $1.id) > ($1.updatedAt, $0.title, $0.id) }
    }

    /// The row of one device artifact; `twin` is what AnyRouter lists under its id, when the list is at hand.
    static func item(_ record: ArtifactRecord, twin: RemoteArtifact? = nil) -> ArtifactListItem {
        guard let remoteID = record.remoteID else {
            return ArtifactListItem(
                origin: .local(record.localID), title: record.title, kind: record.kind, updatedAt: record.updatedAt, visibility: nil)
        }
        return ArtifactListItem(
            origin: .both(local: record.localID, remote: remoteID), title: record.title, kind: record.kind,
            updatedAt: later(record.updatedAt, twin?.updatedAt), visibility: twin.map(\.visibility) ?? record.visibility)
    }

    /// The artifacts a reply made or changed, each once, in the order it touched them. Read from the answers of the two
    /// artifact tools, so a call that failed or is still running gives no card.
    static func cardIDs(_ steps: [ToolStep]) -> [UUID] {
        var seen = Set<UUID>()
        return steps.compactMap { step -> UUID? in
            guard step.call.name == ArtifactToolLogic.createName || step.call.name == ArtifactToolLogic.updateName,
                  let result = step.result, !result.isError, let id = ArtifactToolLogic.artifactID(inReply: result.text),
                  seen.insert(id).inserted
            else { return nil }
            return id
        }
    }

    private static func later(_ date: Date, _ other: Date?) -> Date {
        guard let other else { return date }
        return max(date, other)
    }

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

    static func visibilityName(_ item: ArtifactListItem) -> String {
        switch (item.visibility, item.remoteID) {
        case (.private?, _): "Private"
        case (.unlisted?, _): "Unlisted"
        case (.public?, _): "Public"
        case (nil, .some): "Published"
        case (nil, nil): "Not published"
        }
    }

    static func subtitle(_ item: ArtifactListItem) -> String {
        "\(kindName(item.kind)) · \(visibilityName(item))"
    }

    /// The link to hand to someone else, or nil: a private page opens only for its owner.
    static func shareURL(_ item: ArtifactListItem) -> URL? {
        item.visibility == .unlisted || item.visibility == .public ? item.url : nil
    }

    static func deleteTitle(_ item: ArtifactListItem) -> String? {
        switch item.origin {
        case .local: "Delete"
        case .both: "Remove"
        case .remote: nil
        }
    }

    static func deleteMessage(_ item: ArtifactListItem) -> String {
        item.remoteID == nil
            ? "Its files are removed from this device. This cannot be undone."
            : "The copy on this device is removed. The page on AnyRouter stays."
    }

    /// How the app draws an artifact when its row is tapped. From the files on the device: a page and an SVG in a web
    /// view with no network, the Markdown kinds as formatted text, a sheet as a table, code as its source. A diagram, a
    /// React component, a whiteboard, a design board and an animation need AnyRouter's viewer: it draws them once they
    /// are published, and until then the device shows their source. An artifact with no files here is always drawn by
    /// AnyRouter's viewer.
    static func preview(_ item: ArtifactListItem) -> Preview {
        guard item.localID != nil, let kind = item.kind else { return item.remoteID == nil ? .source : .anyRouter }
        switch kind {
        case .page, .image: return .web
        case .markdown, .document, .slides: return .markdown
        case .sheet: return .table
        case .code: return .source
        case .diagram, .react, .whiteboard, .design, .motion: return item.remoteID == nil ? .source : .anyRouter
        }
    }

    /// View Source is offered when the files are on the device and the artifact is shown as something else.
    static func hasSourceToggle(_ item: ArtifactListItem) -> Bool {
        item.localID != nil && preview(item) != .source
    }

    /// Says what a device artifact shown as source is waiting for, or nil when source is all there is to show.
    static func sourceNote(_ item: ArtifactListItem) -> String? {
        item.kind != .code && item.remoteID == nil && preview(item) == .source ? "Publish it to see it drawn by AnyRouter." : nil
    }

    /// The first artifacts in the list that AnyRouter draws: their pages are fetched before a tap, so they open fast.
    static func prefetchIDs(_ items: [ArtifactListItem], limit: Int = 3) -> [String] {
        Array(items.filter { preview($0) == .anyRouter }.compactMap(\.remoteID).prefix(limit))
    }
}

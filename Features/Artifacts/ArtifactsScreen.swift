import SwiftData
import SwiftUI

/// Artifacts over a chat. On iPhone they are the Make tab, and on iPad an area in the detail column.
struct ArtifactsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ArtifactListItem] = []

    private var path: Binding<[DetailRoute]> {
        Binding(get: { items.map(DetailRoute.artifact) }, set: { items = $0.compactMap(\.artifactItem) })
    }

    var body: some View {
        NavigationStack(path: path) {
            ArtifactsScreen()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
                .navigationDestination(for: DetailRoute.self) { destination in
                    if let item = destination.artifactItem { ArtifactPage(item: item) }
                }
        }
    }
}

/// The page of an artifact that is pushed on a list.
struct ArtifactPage: View {
    let item: ArtifactListItem
    @Query private var records: [ArtifactRecord]

    var body: some View { ArtifactViewer(item: item, record: records.first) }

    init(item: ArtifactListItem) {
        self.item = item
        // An artifact that is only on AnyRouter has no record here.
        let id = item.localID ?? UUID()
        _records = Query(filter: #Predicate<ArtifactRecord> { $0.localID == id })
    }
}

struct ArtifactsScreen: View {
    private enum Sort: String, CaseIterable { case recent = "Recent", name = "Name" }

    /// "Make" in the compact root's Make tab, "Artifacts" in the sheet and on iPad.
    var title = "Artifacts"

    @Environment(AppState.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(ShellModel.self) private var shell
    @Environment(\.modelContext) private var context
    @Query(sort: \ArtifactRecord.updatedAt, order: .reverse) private var records: [ArtifactRecord]
    @State private var remote = ArtifactListLogic.RemoteState.loading
    @State private var query = ""
    @State private var sort: Sort = .recent
    @State private var signInError: String?
    @State private var deleting: ArtifactListItem?

    var body: some View {
        let signedIn = app.account.state.isSignedIn
        let items = ArtifactListLogic.items(local: records, remote: ArtifactListLogic.remoteItems(signedIn: signedIn, state: remote))
        let ordered = sort == .recent ? items : items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let sections = ArtifactListLogic.sections(ordered, query: query)
        List {
            Section("On this device") {
                if sections.onDevice.isEmpty {
                    Text(query.isEmpty ? "Artifacts made in your chats show up here." : "No matches on this device.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("artifacts.device.empty")
                }
                ForEach(sections.onDevice) { row($0) }
            }
            Section("On AnyRouter") {
                ForEach(sections.onAnyRouter) { row($0) }
                if let note = ArtifactListLogic.note(signedIn: signedIn, online: app.network.isOnline, state: remote) {
                    noteRows(note)
                }
                if let signInError { ErrorLabel(signInError) }
            }
        }
        .readableList()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("artifacts.list")
        .searchable(text: $query, prompt: "Search artifacts")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Button("Make something new", systemImage: "plus") { shell.open(.apps) }
                } label: {
                    Label("Sort", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("artifacts.sort")
            }
        }
        .refreshable { await load() }
        .task(id: signedIn) { await load() }
        .task(id: ArtifactListLogic.prefetchIDs(items)) {
            for id in ArtifactListLogic.prefetchIDs(items) { _ = try? await app.loadArtifactPreview(id) }
        }
        .confirmationDialog(
            "Delete “\(deleting?.title ?? "artifact")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { item in
            Button("Delete from This Device", role: .destructive) { delete(item) }
        } message: { item in
            Text(ArtifactListLogic.deleteMessage(item))
        }
    }

    private func row(_ item: ArtifactListItem) -> some View {
        NavigationLink(value: DetailRoute.artifact(item)) {
            Label {
                VStack(alignment: .leading) {
                    Text(item.title).font(.headline)
                    Text("\(ArtifactListLogic.subtitle(item)) · \(item.updatedAt.formatted(.relative(presentation: .named)))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: ArtifactListLogic.symbol(item.kind))
            }
        }
        .accessibilityIdentifier("artifacts.row.\(item.id)")
        // Open and Share Link are buttons on the artifact's page, so VoiceOver needs only Delete here.
        .accessibilityActions { deleteButton(item) }
        // Not `rowActions`: this menu has a preview.
        .contextMenu {
            if let url = item.url {
                Link(destination: url) { Label("Open on AnyRouter", systemImage: "safari") }
            }
            if let url = ArtifactListLogic.shareURL(item) {
                ShareLink(item: url) { Label("Share Link", systemImage: "square.and.arrow.up") }
            }
            Section { deleteButton(item) }
        } preview: {
            // A long press previews the artifact. The preview is its own window, so it is handed what the viewer reads.
            ArtifactPreviewBody(item: item, record: records.first { $0.localID == item.localID })
                .frame(idealWidth: 340, idealHeight: 460)
                .environment(app)
                .environment(settings)
        }
    }

    @ViewBuilder
    private func deleteButton(_ item: ArtifactListItem) -> some View {
        if let title = ArtifactListLogic.deleteTitle(item) {
            Button(title, systemImage: "trash", role: .destructive) { deleting = item }
        }
    }

    @ViewBuilder
    private func noteRows(_ note: ArtifactListLogic.RemoteNote) -> some View {
        switch note {
        case .signIn:
            Button { signIn() } label: { Label("Sign in to see your AnyRouter artifacts", systemImage: "person.crop.circle") }
                .accessibilityIdentifier("artifacts.signin")
        case .offline:
            Label("You're offline. Your AnyRouter artifacts show when you're back online.", systemImage: "wifi.slash")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("artifacts.offline")
        case .loading:
            LabeledContent("Loading") { ProgressView() }
                .accessibilityIdentifier("artifacts.loading")
        case .empty:
            Text("Nothing published yet.")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("artifacts.remote.empty")
        case .failed(let message):
            ErrorLabel(message)
            Button("Try Again") { Task { await load() } }
                .accessibilityIdentifier("artifacts.retry")
        }
    }

    private func load() async {
        guard app.account.state.isSignedIn else { return }
        if case .loaded = remote {} else { remote = .loading }
        do {
            remote = .loaded(try await app.listArtifacts())
        } catch {
            if !Task.isCancelled { remote = .failed(error.localizedDescription) }
        }
    }

    private func signIn() {
        signInError = nil
        Task {
            do { try await app.account.signIn() } catch { signInError = error.localizedDescription }
        }
    }

    private func delete(_ item: ArtifactListItem) {
        guard let record = records.first(where: { $0.localID == item.localID }) else { return }
        try? ArtifactStore(context: context).delete(record)
    }
}

import SwiftData
import SwiftUI

struct AppsSheet: View {
    /// The sheet has a close button; the Apps tab does not, and lists Artifacts.
    var isTab = false
    /// The iPad sidebar has an Artifacts row of its own.
    var listsArtifacts = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var path: [AppsRoute] = []
    @State private var showsRecent = false

    var body: some View {
        NavigationStack(path: $path) {
            AppsScreen(showsRecent: $showsRecent, listsArtifacts: isTab && listsArtifacts) { path.append($0) }
                .toolbar {
                    if !isTab {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                    }
                }
                .navigationDestination(for: AppsRoute.self) { route in
                    switch route {
                    case .extract: ExtractScreen()
                    case .paper: PaperScreen()
                    case .decision, .saved, .custom, .inProgress: AppRunnerEntry(route: route, showsRecent: $showsRecent)
                    }
                }
        }
        .sheet(isPresented: $showsRecent) {
            DecisionRecentList { path = [.inProgress] }
        }
        .onChange(of: app.account.state.isSignedIn, initial: true) { _, signedIn in app.decisions.isSignedIn = signedIn }
        .task {
            let store = app.decisions
            store.attach(context)
            store.loadApps()
            if let text = shell.takeDecisionDraft() {
                store.startCustom(state: text)
                path = [.inProgress]
            }
            await store.loadModels()
        }
    }
}

/// The runner behind a row. It resets the form once, as it opens, and only then shows it, so the screen never flashes
/// the previous run. `.inProgress` keeps what the store already holds.
struct AppRunnerEntry: View {
    @Environment(AppState.self) private var app
    let route: AppsRoute
    @Binding var showsRecent: Bool
    @State private var started: Bool

    init(route: AppsRoute, showsRecent: Binding<Bool>) {
        self.route = route
        _showsRecent = showsRecent
        _started = State(initialValue: route == .inProgress)
    }

    var body: some View {
        if started {
            DecisionRunnerScreen(showsRecent: $showsRecent)
        } else {
            Color.clear.onAppear(perform: begin)
        }
    }

    private func begin() {
        let store = app.decisions
        switch route {
        case .decision(let id): store.start(store.apps.first { $0.id == id })
        case .saved(let id): store.start(store.savedApps.first { $0.id == id })
        case .custom: store.start(nil)
        case .extract, .paper, .inProgress: break
        }
        started = true
    }
}

struct AppsScreen: View {
    @Environment(AppState.self) private var app
    @Query(sort: \SavedDecisionApp.createdAt, order: .reverse) private var saved: [SavedDecisionApp]
    @Environment(ShellModel.self) private var shell
    @Binding var showsRecent: Bool
    /// The Apps tab carries the Artifacts row the chat drawer used to have.
    var listsArtifacts = false
    let open: (AppsRoute) -> Void

    var body: some View {
        @Bindable var store = app.decisions
        let signedIn = app.account.state.isSignedIn
        List {
            if let error = store.appsError {
                Section { ErrorLabel(error) }
            }
            if listsArtifacts {
                Section {
                    Button { shell.open(.artifacts) } label: {
                        Label("Artifacts", systemImage: "square.stack.3d.up").frame(minHeight: 44)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("sidebar-artifacts")
                }
            }
            ForEach(AppsLogic.sections(bundled: store.apps, saved: saved.compactMap { $0.app })) { section in
                Section(section.title) {
                    ForEach(section.entries) { entry in
                        let row = AppRow(model: AppsLogic.row(entry, signedIn: signedIn), route: entry.route)
                        if case .saved(let savedApp) = entry {
                            row.rowActions {
                                Button("Open", systemImage: "arrow.up.forward.app") { open(entry.route) }
                            } delete: {
                                Button("Delete", systemImage: "trash", role: .destructive) { store.deleteApp(savedApp.id) }
                            }
                        } else {
                            row
                        }
                    }
                }
            }
        }
        .readableList()
        .undoBar($store.undo)
        .navigationTitle("Apps")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsRecent = true } label: { Label("Recent", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("apps-recent")
            }
        }
        .onChange(of: saved.map(\.id), initial: true) { store.savedApps = saved.compactMap { $0.app } }
    }
}

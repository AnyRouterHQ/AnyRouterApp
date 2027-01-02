import SwiftData
import SwiftUI

/// Apps over a chat. It ends with what is open in it. On iPad the Apps area is in the detail column.
struct AppsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apps = OpenApps()
    @State private var showsRecent = false

    private var path: Binding<[DetailRoute]> {
        Binding(get: { apps.path.map(DetailRoute.apps) }, set: { apps.path = $0.compactMap(\.appsRoute) })
    }

    var body: some View {
        NavigationStack(path: path) {
            AppsScreen(showsRecent: $showsRecent) { apps.path.append($0) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
                .navigationDestination(for: DetailRoute.self) { destination in
                    if let route = destination.appsRoute { AppsPage(route: route, apps: apps, showsRecent: $showsRecent) }
                }
        }
        .modifier(AppsWork(apps: apps, showsRecent: $showsRecent))
    }
}

/// What the stack with Apps in it loads and presents, whatever page of it is open.
struct AppsWork: ViewModifier {
    let apps: OpenApps
    @Binding var showsRecent: Bool
    /// Off while the detail column shows something else.
    var isOpen = true

    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showsRecent) {
                DecisionRecentList { apps.path = [.inProgress] }
            }
            .onChange(of: app.account.state.isSignedIn, initial: true) { _, signedIn in app.decisions.isSignedIn = signedIn }
            .task(id: isOpen) {
                guard isOpen else { return }
                let store = app.decisions
                store.attach(context)
                store.loadApps()
                if let text = shell.takeDecisionDraft() {
                    store.startCustom(state: text)
                    apps.path = [.inProgress]
                }
                await store.loadModels()
            }
    }
}

struct AppsPage: View {
    let route: AppsRoute
    let apps: OpenApps
    @Binding var showsRecent: Bool

    var body: some View {
        switch route {
        case .extract: ExtractScreen(session: apps.extract)
        case .paper: PaperScreen(session: apps.paper)
        case .decision, .saved, .custom, .inProgress: AppRunnerEntry(route: route, apps: apps, showsRecent: $showsRecent)
        }
    }
}

/// The runner behind a row. It resets the form once, as it opens, and only then shows it, so the screen never flashes
/// the previous run. `.inProgress`, and one that the window comes back to, keep what the store already holds.
struct AppRunnerEntry: View {
    @Environment(AppState.self) private var app
    let route: AppsRoute
    let apps: OpenApps
    @Binding var showsRecent: Bool
    @State private var started: Bool

    init(route: AppsRoute, apps: OpenApps, showsRecent: Binding<Bool>) {
        self.route = route
        self.apps = apps
        _showsRecent = showsRecent
        _started = State(initialValue: route == .inProgress || route == apps.started)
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
        apps.started = route
    }
}

struct AppsScreen: View {
    @Environment(AppState.self) private var app
    @Query(sort: \SavedDecisionApp.createdAt, order: .reverse) private var saved: [SavedDecisionApp]
    @Binding var showsRecent: Bool
    let open: (AppsRoute) -> Void

    var body: some View {
        @Bindable var store = app.decisions
        let signedIn = app.account.state.isSignedIn
        List {
            if let error = store.appsError {
                Section { ErrorLabel(error) }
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

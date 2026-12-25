import SwiftUI

struct ModelPickerSheet: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let currentID: String?
    let requirement: ModelRequirement
    let onSelect: (ModelDescriptor) -> Void
    /// A sheet closes with the × button; a popover (iPad) closes with a tap outside, so it has none.
    let showsClose: Bool

    @State private var tab: PickerTab
    /// The kind on show. Only a requirement that allows several kinds shows the control that changes it.
    @State private var kind: ModelKind
    @State private var query = ""
    /// `query` after a short pause, so a long list is not rebuilt on every keystroke.
    @State private var debouncedQuery = ""
    @State private var sort: PickerSort = .topUsage
    @State private var signInError: String?
    @State private var keyExplainer: ModelDescriptor?
    @State private var path: [Page] = []
    @State private var detent = PresentationDetent.large
    @State private var cloudFilter: ModelFilter
    @State private var localFilter: LocalFilter
    @State private var showsAll = false

    private let filterStore: PickerFilterStore

    private let picksConfig = TopPicksConfig.bundled()
    private static let providerKeysURL = URL(string: "https://anyrouter.dev/dashboard/byok")!

    init(currentID: String?, requirement: ModelRequirement = .chat, showsClose: Bool = true,
         defaults: UserDefaults = PickerFilterStore.standardDefaults, onSelect: @escaping (ModelDescriptor) -> Void) {
        self.currentID = currentID
        self.requirement = requirement
        self.showsClose = showsClose
        self.onSelect = onSelect
        let store = PickerFilterStore(defaults: defaults)
        filterStore = store
        _cloudFilter = State(initialValue: store.cloud())
        _localFilter = State(initialValue: store.local())
        _tab = State(initialValue: .opening(currentID: currentID, allowsLocal: requirement.allowsLocal))
        _kind = State(initialValue: requirement.kinds[0])
        _detent = State(initialValue: DemoData.opensPickerAtMedium ? .medium : .large)
    }

    /// The pages this sheet pushes, so none of them opens as a sheet on the sheet.
    private enum Page: Hashable {
        case details(ModelDescriptor), signIn(ModelDescriptor), filters, notAvailable
    }

    private struct Shown {
        var local: [ModelDescriptor] = []
        var cloud = CloudList(topPicks: [], rest: [])
        /// Apple Intelligence on Private Cloud Compute, in the Cloud scope.
        var apple: [ModelDescriptor] = []
        var unavailable: [PickerUnavailableModel] = []
    }

    private var shown: Shown {
        switch tab {
        case .onDevice, .local:
            let split = localAvailability
            return Shown(local: localModels(split.available), unavailable: localUnavailable(split.unavailable))
        case .cloud:
            let split = cloudAvailability
            let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let apple = split.available.filter {
                $0.source == .apple && CloudListLogic.isListed($0, needle: needle, filter: cloudFilter, prefs: models.cloudPrefs)
            }
            return Shown(cloud: cloudList(split.available), apple: apple, unavailable: cloudUnavailable(split.unavailable))
        }
    }

    var body: some View {
        let shown = shown
        return NavigationStack(path: $path) {
            List {
                if app.network.isOffline { offlineSection }
                switch tab {
                case .onDevice, .local: localRows(shown.local, unavailable: shown.unavailable)
                case .cloud: cloudRows(shown)
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .details(let model):
                    CloudModelDetailView(model: model, usage: models.weeklyUsage[model.wireID])
                case .signIn(let model):
                    CloudSignInPage(
                        model: model, error: signInError, isWorking: isSigningIn,
                        signIn: { signIn($0, for: model) }, notNow: { _ = path.popLast() })
                case .filters:
                    ModelFilterForm(
                        tab: tab, cloud: $cloudFilter, local: $localFilter,
                        providers: ModelFilter.providers(in: listed))
                case .notAvailable:
                    UnavailableModelsList(items: shown.unavailable, device: DeviceName.current, onFix: fix)
                }
            }
            .overlay { stateOverlay(shown) }
            .task(id: query) {
                if query.isEmpty { debouncedQuery = ""; return }
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { debouncedQuery = query }
            }
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            // In the bar under the title, not floating at the bottom: at the medium detent the floating field covered the
            // last rows (Browse models), and the list now ends at the sheet's edge (screenshots 46107915397).
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search models")
            // A bar, not an inset, so the list gets the scroll edge effect under the tabs (design review #8).
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if requirement.kinds.count > 1 {
                        Picker("Kind", selection: $kind) {
                            ForEach(requirement.kinds, id: \.self) { Label($0.label, systemImage: $0.systemImage).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("model-picker.kind")
                    }
                    Picker("Source", selection: $tab) {
                        ForEach(PickerTab.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
            .toolbar {
                if showsClose {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
                // One system model needs no filter.
                if tab != .onDevice {
                    ToolbarItem(placement: .primaryAction) { filterButton }
                }
                if tab == .cloud {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker("Sort", selection: $sort) {
                                ForEach(PickerSort.allCases) { Text($0.title).tag($0) }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: cloudFilter) { filterStore.save(cloud: cloudFilter) }
        // Only chat models run on the device, so another kind is in the Cloud scope.
        .onChange(of: kind) { if kind != .chat { tab = .cloud } }
        .onChange(of: localFilter) { filterStore.save(local: localFilter) }
        .alert("Needs your provider key", isPresented: Binding(
            get: { keyExplainer != nil }, set: { if !$0 { keyExplainer = nil } }
        )) {
            Button("Open provider keys") { openURL(Self.providerKeysURL) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(keyExplainer?.shortName ?? "This model") runs on your own provider account. Add the key in your AnyRouter dashboard, then pick it here.")
        }
    }

    /// The plain glyph: the toolbar's glass is already the circle, and the circled symbol read larger than the close x
    /// beside it (operator: icons of one size). The badge counts the active filters.
    private var filterButton: some View {
        Button { path.append(.filters) } label: {
            Label("Filter", systemImage: "line.3.horizontal.decrease")
        }
        .badge(activeFilterCount)
        .accessibilityValue(activeFilterCount > 0 ? "\(activeFilterCount) active" : "none")
        .accessibilityIdentifier("model-filter")
    }

    private var offlineSection: some View {
        Section {
            Label(OfflineLogic.pickerNote, systemImage: "wifi.slash")
            if let suggestion = OfflineLogic.suggestedModel(in: listed) {
                Button { choose(suggestion) } label: { Label("Use \(suggestion.shortName)", systemImage: "iphone") }
                    .accessibilityIdentifier("model-picker.offline-suggestion")
            }
        } header: {
            Text(OfflineLogic.label)
        }
    }

    private var signedIn: Bool { app.account.state.isSignedIn }

    private var listed: [ModelDescriptor] { models.listed(for: requirement, kind: kind) }

    private var cloudFailure: String? {
        kind == .chat ? models.loadFailures[.anyrouter] : models.kindLoadFailure
    }

    /// The filters belong to the downloaded models; the system ones always show.
    private var deviceFilter: LocalFilter { tab == .local ? localFilter : LocalFilter() }

    /// The system's or the downloaded models, split by what this device can use now. A catalog model that is not
    /// downloaded is not listed: Browse models is the way to it.
    private var localAvailability: ModelAvailability {
        let catalog = requirement.allowsLocal ? app.hub.catalog : []
        let entries = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ModelAvailabilityLogic.partition(
            listed.filter { PickerTab.of($0.id) == tab },
            signedIn: signedIn, summary: app.account.summary, engineNote: { entries[$0.id]?.unavailableReason })
    }

    private func localUnavailable(_ items: [PickerUnavailableModel]) -> [PickerUnavailableModel] {
        let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            (needle.isEmpty || ModelPickerLogic.matches(item.model, needle))
                && deviceFilter.matches(item.model, fit: fitVerdict(for: item.model))
        }
    }

    private func localModels(_ usable: [ModelDescriptor]) -> [ModelDescriptor] {
        let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = usable
        let searched = needle.isEmpty ? local : local.filter { ModelPickerLogic.matches($0, needle) }
        let matched = searched.filter { deviceFilter.matches($0, fit: fitVerdict(for: $0)) }
        return matched.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    @ViewBuilder
    private func localRows(_ list: [ModelDescriptor], unavailable: [PickerUnavailableModel]) -> some View {
        if !requirement.allowsLocal {
            EmptyView()
        } else if tab == .local {
            downloadedSection(list)
        } else if !list.isEmpty {
            Section { ForEach(list) { modelButton($0) } }
        }
        notAvailableRow(unavailable)
    }

    private func downloadedSection(_ list: [ModelDescriptor]) -> some View {
        Section("Downloaded") {
            ForEach(list) { model in
                modelButton(model, fitBadge: fitBadge(for: model))
            }
            // A row at the end of the list, not a button floating over it: at the medium height the floating one
            // covered the last model (operator's device).
            Button {
                shell.browseModels()
                dismiss()
            } label: {
                Label("Browse models", systemImage: "square.stack.3d.up")
            }
            .accessibilityIdentifier("model-picker.browse")
        }
    }

    @ViewBuilder
    private func notAvailableRow(_ items: [PickerUnavailableModel]) -> some View {
        if !items.isEmpty {
            Section {
                NavigationLink(value: Page.notAvailable) {
                    LabeledContent("Not available") { Text(items.count, format: .number) }
                }
                .accessibilityIdentifier("model-picker.not-available")
            } footer: {
                Text("Models you cannot use now, and why.")
            }
        }
    }

    private func fix(_ item: PickerUnavailableModel, _ fix: ModelUnavailableReason.Fix) {
        switch fix {
        case .signIn:
            askToSignIn(for: item.model)
        case .addKey:
            keyExplainer = item.model
        }
    }

    private func fitVerdict(for model: ModelDescriptor) -> ModelFit? {
        guard model.source == .gguf || model.source == .mlx else { return nil }
        return app.hub.catalog.first(where: { $0.id == model.id })?.fitDetail?.verdict
    }

    private var activeFilterCount: Int { tab == .cloud ? cloudFilter.activeCount : deviceFilter.activeCount }

    private func fitBadge(for model: ModelDescriptor) -> String? {
        guard model.source == .gguf || model.source == .mlx else { return nil }
        if app.hub.offCatalogModels.contains(where: { $0.id == model.id }) { return StorageInventoryLogic.offCatalogNote }
        guard let detail = app.hub.catalog.first(where: { $0.id == model.id })?.fitDetail else { return nil }
        return FitText.badge(detail, device: DeviceName.current)
    }

    private var cloudAvailability: ModelAvailability {
        ModelAvailabilityLogic.partition(
            listed.filter { PickerTab.of($0.id) == .cloud }, signedIn: signedIn, summary: app.account.summary)
    }

    private func cloudUnavailable(_ items: [PickerUnavailableModel]) -> [PickerUnavailableModel] {
        let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter {
            CloudListLogic.isListed($0.model, needle: needle, filter: cloudFilter, prefs: models.cloudPrefs)
        }
    }

    private func cloudList(_ usable: [ModelDescriptor]) -> CloudList {
        CloudListLogic.arrange(
            models: usable, query: debouncedQuery, sort: sort, usageRank: models.usageRank,
            showUnusable: app.account.state.isSignedIn,
            picks: TopPicks.compose(config: picksConfig, models: listed, usageRank: models.usageRank),
            filter: cloudFilter, prefs: models.cloudPrefs, currentID: currentID,
            short: !showsAll && sort == .topUsage && !cloudFilter.isActive, signedIn: app.account.state.isSignedIn)
    }

    /// Why AnyRouter lists nothing at all, nil when it has models or a search or a filter emptied the list.
    private func anyRouterEmptyReason(_ shown: Shown) -> CloudEmptyReason? {
        guard debouncedQuery.isEmpty, !cloudFilter.isActive, shown.cloud.isEmpty,
              !shown.unavailable.contains(where: { $0.model.source == .anyrouter }) else { return nil }
        return CloudEmptyReason.reason(models: listed, failure: cloudFailure, isLoading: models.isLoading)
    }

    @ViewBuilder
    private func cloudRows(_ shown: Shown) -> some View {
        if !shown.apple.isEmpty {
            Section("Apple") { ForEach(shown.apple) { modelButton($0) } }
        }
        if let reason = anyRouterEmptyReason(shown) {
            // With no Apple row the same view fills the empty list (`stateOverlay`).
            if !shown.apple.isEmpty {
                Section { CloudListEmptyState(reason: reason, retry: { Task { await models.refresh() } }) }
                notAvailableRow(shown.unavailable)
            }
        } else {
            anyRouterRows(shown.cloud, unavailable: shown.unavailable)
        }
    }

    @ViewBuilder
    private func anyRouterRows(_ list: CloudList, unavailable: [PickerUnavailableModel]) -> some View {
        let locked = unavailable.map(\.model).filter { $0.source == .anyrouter }
        if !signedIn, let target = locked.first(where: { $0.id == ModelDescriptor.autoRouterID }) ?? locked.first {
            Section {
                Button { askToSignIn(for: target) } label: {
                    Label("Sign in to use AnyRouter models", systemImage: "person.crop.circle")
                }
                .accessibilityIdentifier("model-picker.sign-in")
            }
        }
        if let failure = cloudFailure, !models.isLoading, !list.isEmpty {
            CloudListStaleNotice(message: failure) { Task { await models.refresh() } }
        }
        if let current = list.current {
            Section("Current") { modelButton(current) }
        }
        if !list.starred.isEmpty {
            Section("Starred") { ForEach(list.starred) { modelButton($0) } }
        }
        if !list.topPicks.isEmpty {
            Section("Top picks") { ForEach(list.topPicks) { modelButton($0) } }
        }
        let split = CloudListLogic.splitFree(
            list.rest, sort: sort, searching: !debouncedQuery.isEmpty, isShort: list.isShort)
        if !split.free.isEmpty {
            Section("Free") { ForEach(split.free) { modelButton($0) } }
                .accessibilityIdentifier("model-picker.free")
        }
        if !split.others.isEmpty {
            Section {
                ForEach(split.others) { modelButton($0) }
            } header: {
                if list.isShort {
                    Text("Top this week")
                } else if !list.topPicks.isEmpty || !list.starred.isEmpty || !split.free.isEmpty {
                    Text("All models")
                }
            }
        }
        if list.moreCount > 0 {
            Section {
                Button("Show all models") { showsAll = true }
                    .accessibilityIdentifier("show-all-models")
            } footer: {
                Text("\(list.moreCount) more. Search to find any model.")
            }
        }
        notAvailableRow(unavailable)
    }

    @ViewBuilder
    private func stateOverlay(_ shown: Shown) -> some View {
        if tab == .cloud {
            // The list is public, so it shows signed out too. Only an empty list needs saying why.
            if let reason = anyRouterEmptyReason(shown) {
                if shown.apple.isEmpty { CloudListEmptyState(reason: reason, retry: { Task { await models.refresh() } }) }
            } else if shown.cloud.isEmpty, shown.apple.isEmpty, shown.unavailable.isEmpty {
                noMatches(clear: { cloudFilter = ModelFilter() }, isFiltered: cloudFilter.isActive)
            }
        } else if !requirement.allowsLocal {
            ContentUnavailableView(
                "No local models", systemImage: "iphone.slash",
                description: Text("Decisions run on AnyRouter decision models. None run on this device."))
        } else if shown.local.isEmpty, shown.unavailable.isEmpty, !debouncedQuery.isEmpty || deviceFilter.isActive {
            noMatches(clear: { localFilter = LocalFilter() }, isFiltered: deviceFilter.isActive)
        }
    }

    private func noMatches(clear: @escaping () -> Void, isFiltered: Bool) -> some View {
        ContentUnavailableView {
            Label(debouncedQuery.isEmpty ? "No matching models" : "No results for “\(debouncedQuery)”", systemImage: "magnifyingglass")
        } description: {
            Text(isFiltered ? "Try a different search or clear the filters." : "Check the spelling or try a new search.")
        } actions: {
            if isFiltered { Button("Clear filters", action: clear).buttonStyle(.bordered) }
        }
    }

    private func modelButton(_ model: ModelDescriptor, fitBadge: String? = nil) -> some View {
        let skipped = app.network.isOffline && OfflineLogic.needsNetwork(model)
        return HStack(spacing: 8) {
            Button {
                choose(model)
            } label: {
                ModelRowView(
                    row: PickerRow.make(
                        model, fitBadge: fitBadge,
                        usage: CloudListLogic.rowUsage(of: model, sort: sort, in: models.weeklyUsage)),
                    isCurrent: currentID == model.id)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .disabled(skipped)
            if skipped { Text(OfflineLogic.label).font(.footnote).foregroundStyle(.secondary) }
            // The way to the page with Star and Hide that needs no long press.
            if model.source == .anyrouter {
                Button { path.append(.details(model)) } label: {
                    Label("Details of \(model.shortName)", systemImage: "info.circle").labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("model-info.\(model.id)")
            }
        }
        .rowActions {
            if model.source == .anyrouter {
                CloudModelActions(models: models).menu(model, showDetails: { path.append(.details(model)) })
            }
        }
    }

    private func askToSignIn(for model: ModelDescriptor) {
        signInError = nil
        path.append(.signIn(model))
    }

    private func choose(_ model: ModelDescriptor) {
        switch CloudSignInLogic.tap(model, signedIn: app.account.state.isSignedIn) {
        case .select:
            onSelect(model)
            dismiss()
        case .signIn:
            askToSignIn(for: model)
        case .explainKey:
            keyExplainer = model
        case .ignore:
            break
        }
    }

    private var isSigningIn: Bool {
        if case .signingIn = app.account.state { return true }
        return false
    }

    private func signIn(_ mode: AuthMode, for model: ModelDescriptor) {
        signInError = nil
        Task {
            do {
                let outcome = try await CloudSignInLogic.signIn(
                    mode: mode, then: model, account: app.account, models: models, requirement: requirement)
                switch outcome {
                case .selected(let picked):
                    path = []
                    choose(picked)
                case .signedInOnly: path = []
                case .stillSignedOut: break
                }
            } catch {
                signInError = error.localizedDescription
            }
        }
    }
}

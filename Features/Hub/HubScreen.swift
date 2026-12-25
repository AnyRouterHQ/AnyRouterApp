import SwiftUI

/// On-Device Models over the form of a bot, which keeps what was typed. Everywhere else it opens in Settings.
struct HubSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LocalModelsScreen()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
        }
    }
}

struct HubScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    @State private var query = ""
    @State private var sort = FamilySort.recommended
    @State private var filter = FamilyFilter()
    @State private var showsRepoSearch = false
    @State private var showsAddByLink = false
    @State private var freeBytes: Int64?
    @State private var prompts = LocalModelPrompts()
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 22

    private var hub: any ModelHubService { app.hub }
    private var device: String { DeviceName.current }
    private var actions: LocalModelActions {
        LocalModelActions(hub: hub, models: models, memory: app.memory, prompts: prompts)
    }

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var sections: HubLogic.Sections {
        HubLogic.sections(catalog: hub.catalog, state: { hub.downloadState(for: $0) }, query: needle)
    }

    /// Installed and downloading models always show: they are the person's own, whatever the filter says.
    private var installed: [LocalModelEntry] { sections.installed }

    private var downloading: [LocalModelEntry] {
        sections.available.filter { hub.downloadState(for: $0.id).isActive }
    }

    /// The short list of sizes that run well on this device, best first. Not shown while searching, and not for models
    /// that are already installed or downloading: those have their own sections.
    private var recommended: [LocalModelEntry] {
        guard needle.isEmpty else { return [] }
        return FamilyLogic.recommendedEntries(from: hub.families).filter { entry in
            let state = hub.downloadState(for: entry.id)
            return state != .installed && !state.isActive
        }
    }

    private var families: [LocalModelFamily] {
        let matched = needle.isEmpty ? hub.families : hub.families.filter { HubListOptions.matches($0, needle) }
        return FamilyLogic.apply(matched, sort: sort, filter: filter)
    }

    /// Models that are in no family (added by the user or found on Hugging Face) and not on the device yet.
    private var ungrouped: [LocalModelEntry] {
        hub.ungroupedModels.filter { entry in
            !hub.downloadState(for: entry.id).isActive && hub.downloadState(for: entry.id) != .installed
                && filter.keeps(entry) && (needle.isEmpty || HubLogic.matches(entry, needle))
        }
    }

    private var appleModel: ModelDescriptor? {
        models.models.first { $0.id == AppleFoundationEngine.modelID && $0.isInstalled }
    }

    private var showsApple: Bool {
        appleModel != nil && (needle.isEmpty || "Apple Intelligence".localizedCaseInsensitiveContains(needle))
            && (filter.engines.isEmpty || filter.engines.contains(.apple)) && filter.tags.isEmpty
    }

    private var installedIDs: [String] {
        hub.catalog.filter { hub.downloadState(for: $0.id) == .installed }.map(\.id)
    }

    private var usedBytes: Int64 {
        hub.catalog.filter { hub.downloadState(for: $0.id) == .installed }.reduce(0) { $0 + ($1.descriptor.sizeBytes ?? 0) }
    }

    private var isEmpty: Bool {
        installed.isEmpty && downloading.isEmpty && families.isEmpty && ungrouped.isEmpty && !showsApple
    }

    var body: some View {
        List {
            if let error = hub.lastError {
                Section { FixRow(text: error, fix: hub.catalog.isEmpty ? "Load the list again" : nil) { Task { await hub.refreshCatalog() } } }
            }
            Section {
                LabeledContent("Storage", value: HubListOptions.storageSummary(usedBytes: usedBytes, freeBytes: freeBytes))
                    .accessibilityIdentifier("hub.storage")
            } footer: {
                if let note = hub.memoryLimitNote { Text(note) }
            }
            if !installed.isEmpty || showsApple {
                Section("On this \(device)") {
                    if showsApple, let appleModel { appleRow(appleModel) }
                    ForEach(installed) { HubModelLink(entry: $0, actions: actions) }
                }
            }
            if !downloading.isEmpty {
                Section("Downloading") {
                    ForEach(downloading) { HubModelLink(entry: $0, actions: actions) }
                    UseAppWhileDownloading()
                }
            }
            if !recommended.isEmpty {
                Section("Recommended for this \(device)") {
                    ForEach(recommended) { HubModelLink(entry: $0, actions: actions) }
                }
                .accessibilityIdentifier("hub.recommended")
            }
            if !families.isEmpty || !ungrouped.isEmpty {
                Section("Available") {
                    ForEach(families) { family in
                        NavigationLink {
                            FamilyDetailView(family: family, filter: filter)
                        } label: {
                            ListRow(family.name, subtitle: familySubtitle(family)) {
                                ModelLogo(brand: familyBrand(family), size: logoSize)
                            }
                        }
                    }
                    ForEach(ungrouped) { HubModelLink(entry: $0, actions: actions) }
                }
            }
            if !needle.isEmpty {
                Section {
                    Button("Search Hugging Face for “\(needle)”", systemImage: "magnifyingglass") { showsRepoSearch = true }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("hub.list")
        .navigationTitle("Browse models")
        .navigationBarTitleDisplayMode(.inline)
        // Always in the bar, as in the model picker: the automatic field stayed hidden until the list was pulled down.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search models")
        .overlay {
            if isEmpty {
                if needle.isEmpty {
                    ContentUnavailableView("No models", systemImage: "cube",
                                           description: Text("Pull down to refresh the catalog, or add a model by link."))
                } else {
                    ContentUnavailableView.search(text: needle)
                }
            }
        }
        .toolbar { toolbarContent }
        .refreshable { await hub.refreshCatalog() }
        .sheet(isPresented: $showsRepoSearch) { RepoSearchSheet(query: needle).presentationSizing(.page) }
        .sheet(isPresented: $showsAddByLink) { AddByLinkSheet() }
        .modifier(LocalModelDialogs(prompts: prompts, hub: hub, device: device))
        .onChange(of: installedIDs) { Task { await models.refresh() } }
        .task {
            await app.memory.refresh()
            freeBytes = Self.freeDiskBytes()
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(FamilySort.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityIdentifier("hub.sort")
            Menu {
                Toggle("Fits this \(device)", isOn: $filter.fitsOnly)
                Section("Engine") {
                    ForEach([ModelSource.gguf, .mlx], id: \.self) { source in
                        Toggle(HubListOptions.engineName(source), isOn: engineBinding(source))
                    }
                }
                let tags = FamilyLogic.tags(in: hub.families)
                if !tags.isEmpty {
                    Section("Capabilities") {
                        ForEach(tags, id: \.self) { name in
                            Toggle(name.capitalized, isOn: tagBinding(name))
                        }
                    }
                }
                Section("Size") {
                    ForEach(SizeBucket.allCases) { bucket in
                        Toggle(bucket.title, isOn: sizeBinding(bucket))
                    }
                }
                if filter.isChanged { Button("Reset filters", role: .destructive) { filter = FamilyFilter() } }
            } label: {
                Label("Filter", systemImage: filter.isChanged
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .accessibilityIdentifier("hub.filter")
            Button("Add by link", systemImage: "plus") { showsAddByLink = true }
                .accessibilityIdentifier("hub.add")
        }
    }

    private func engineBinding(_ source: ModelSource) -> Binding<Bool> {
        Binding(
            get: { filter.engines.contains(source) },
            set: { on in if on { filter.engines.insert(source) } else { filter.engines.remove(source) } }
        )
    }

    private func tagBinding(_ name: String) -> Binding<Bool> {
        Binding(
            get: { filter.tags.contains(name) },
            set: { on in if on { filter.tags.insert(name) } else { filter.tags.remove(name) } }
        )
    }

    private func sizeBinding(_ bucket: SizeBucket) -> Binding<Bool> {
        Binding(
            get: { filter.sizes.contains(bucket) },
            set: { on in if on { filter.sizes.insert(bucket) } else { filter.sizes.remove(bucket) } }
        )
    }

    /// Who made it and how many sizes fit, then its badges and tags on the second line.
    private func familySubtitle(_ family: LocalModelFamily) -> String {
        let made = [family.publisher, FamilyLogic.fitSummary(family, device: DeviceName.current)].filter { !$0.isEmpty }
        let extras = (family.badges + family.tags).map(\.capitalized)
        return [made.joined(separator: " · "), extras.joined(separator: " · ")].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func familyBrand(_ family: LocalModelFamily) -> ModelBrand {
        guard let first = family.variants.first else { return .unknown }
        return ModelBrand.resolve(first.descriptor)
    }

    private func appleRow(_ model: ModelDescriptor) -> some View {
        ListRow(model.shortName, subtitle: "Built in · On device") {
            ModelLogo(brand: ModelBrand.resolve(model), size: logoSize)
        } accessory: {
            if models.selected?.id == model.id { DefaultBadge() }
        }
        .contextMenu { Button("Set as Default", systemImage: "star") { models.select(model) } }
    }

    static func freeDiskBytes() -> Int64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

struct RepoSearchSheet: View {
    let query: String

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var hits: [RepoHit] = []
    @State private var isLoading = true
    @State private var errorText: String?

    private var hub: any ModelHubService { app.hub }

    var body: some View {
        NavigationStack {
            List {
                if let errorText { FixRow(text: errorText, fix: "Try again", isWorking: isLoading) { Task { await search() } } }
                ForEach(hits) { hit in
                    NavigationLink {
                        RepoFilesView(hit: hit)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.repo)
                            Text(subtitle(hit)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Hugging Face")
            .navigationBarTitleDisplayMode(.inline)
            .overlay {
                if isLoading { ProgressView() }
                else if hits.isEmpty && errorText == nil { ContentUnavailableView.search(text: query) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
        .task { await search() }
    }

    private func subtitle(_ hit: RepoHit) -> String {
        var parts = [HubListOptions.engineName(hit.source)]
        if let d = hit.downloads { parts.append("\(d.formatted(.number.notation(.compactName))) downloads") }
        return parts.joined(separator: " · ")
    }

    private func search() async {
        isLoading = true
        do {
            hits = try await hub.searchRepos(query)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

private struct RepoFilesView: View {
    let hit: RepoHit

    @Environment(AppState.self) private var app

    @State private var files: [LocalModelEntry] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        List {
            if let errorText { FixRow(text: errorText, fix: "Try again", isWorking: isLoading) { Task { await load() } } }
            ForEach(files) { entry in
                NavigationLink {
                    ModelDetailView(entry: entry)
                } label: {
                    ModelRow(entry: entry, state: app.hub.downloadState(for: entry.id))
                }
            }
        }
        .navigationTitle(hit.repo)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if isLoading { ProgressView() }
            else if files.isEmpty && errorText == nil {
                ContentUnavailableView("No usable files", systemImage: "doc", description: Text("This repo has no model files the app can run."))
            }
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        do {
            files = try await app.hub.entries(for: hit)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

struct AddByLinkSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var format = ModelSource.gguf
    @State private var errorText: String?
    @State private var isBusy = false
    @State private var asksToDiscard = false

    private var repo: String? { SettingsLogic.parseRepo(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("huggingface.co/org/model", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("hub.add.field")
                    PasteButton(payloadType: String.self) { strings in
                        if let first = strings.first { text = first }
                    }
                } footer: {
                    Text("Paste a Hugging Face link or write org/model.")
                }
                Section {
                    Picker("Format", selection: $format) {
                        Text("GGUF").tag(ModelSource.gguf)
                        Text("MLX").tag(ModelSource.mlx)
                    }
                    .pickerStyle(.segmented)
                }
                if let errorText {
                    Section { ErrorLabel(errorText) }
                }
            }
            .navigationTitle("Add by link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { if text.isEmpty { dismiss() } else { asksToDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", role: .confirm) { add() }.disabled(repo == nil || isBusy)
                }
            }
        }
        .asksToDiscard(!text.isEmpty, isAsking: $asksToDiscard)
        .presentationDetents([.medium])
        .presentationSizing(.form)
    }

    private func add() {
        guard let repo else { return }
        isBusy = true
        Task {
            do {
                try await app.hub.addRepo(RepoHit(repo: repo, source: format, downloads: nil, likes: nil))
                await app.hub.reload()
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            isBusy = false
        }
    }
}

import SwiftUI

struct LocalModelsScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    @State private var prompts = LocalModelPrompts()
    @State private var freeBytes: Int64?
    @State private var detail: LocalModelEntry?
    @State private var showsDefaultModel = false
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 22

    private var hub: any ModelHubService { app.hub }
    private var device: String { DeviceName.current }
    private var actions: LocalModelActions {
        LocalModelActions(hub: hub, models: models, memory: app.memory, prompts: prompts)
    }

    private var apple: ModelDescriptor? { models.models.first { $0.source == .apple } }
    /// Catalog models on disk, and models whose catalog entry is gone: those still load and can be deleted here.
    private var installed: [LocalModelEntry] {
        LocalModelsLogic.installed(in: hub)
    }
    private var featured: [LocalModelEntry] { LocalModelsLogic.featured(families: hub.families, state: { hub.downloadState(for: $0) }) }
    private var downloading: [LocalModelEntry] { hub.catalog.filter { hub.downloadState(for: $0.id).isActive } }
    private var sourceCount: Int {
        CatalogSourcesLogic.sources(
            catalog: hub.catalog, remoteURL: hub.remoteCatalogURL, usesDevelopmentCatalog: hub.usesDevelopmentCatalog).count
    }

    var body: some View {
        List {
            if let note = models.defaultNote {
                Section { FixRow(text: note, fix: "Choose a model") { showsDefaultModel = true } }
            }
            if let error = hub.lastError {
                Section { FixRow(text: error, fix: hub.catalog.isEmpty ? "Load the list again" : nil) { Task { await hub.refreshCatalog() } } }
            }
            onDeviceSection
            if !downloading.isEmpty {
                Section("Downloading") {
                    ForEach(downloading) { row($0) }
                    UseAppWhileDownloading()
                }
            }
            huggingFaceSection
            voiceSection
            Section {
                NavigationLink("Advanced") { LocalModelsAdvancedScreen(sourceCount: sourceCount) }
                    .accessibilityIdentifier("local.advanced")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where the model list comes from.")
                    if let note = hub.memoryLimitNote { Text(note) }
                    Text(LocalModelsLogic.disclaimer)
                }
            }
        }
        .listStyle(.insetGrouped)
        .readableList()
        .accessibilityIdentifier("local.list")
        .navigationTitle("On-Device Models")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $detail) { ModelDetailView(entry: $0) }
        .refreshable { await hub.refreshCatalog() }
        // Browse models leads to this page.
        .defaultModelPicker(isPresented: $showsDefaultModel) {}
        .modifier(LocalModelDialogs(prompts: prompts, hub: hub, device: device))
        .onChange(of: installed.map(\.id)) { Task { await models.refresh() } }
        .task {
            await app.memory.refresh()
            freeBytes = HubScreen.freeDiskBytes()
            await app.voice.rescanStorage()
        }
    }

    /// What can answer here now, then what it takes on disk.
    private var onDeviceSection: some View {
        Section("On This \(device)") {
            if let apple { appleRow(apple) }
            ForEach(installed) { HubModelLink(entry: $0, actions: actions) }
            NavigationLink {
                ModelStorageScreen()
            } label: {
                ListRow("Storage", subtitle: StorageInventoryLogic.summary(hub.storageItems + app.voice.storageItems, freeBytes: freeBytes)) {
                    Image(systemName: "internaldrive")
                }
            }
            .accessibilityIdentifier("local.storage")
        }
    }

    private func appleRow(_ apple: ModelDescriptor) -> some View {
        NavigationLink {
            AppleModelScreen(model: apple)
        } label: {
            ListRow(apple.shortName, subtitle: LocalModelsLogic.appleStatus(apple)) {
                ModelLogo(brand: ModelBrand.resolve(apple), size: logoSize)
            } accessory: {
                if models.selected?.id == apple.id { DefaultBadge() }
            }
        }
        .accessibilityIdentifier("local.apple")
    }

    private var huggingFaceSection: some View {
        Section("From Hugging Face") {
            ForEach(featured) { row($0) }
            NavigationLink {
                HubScreen()
            } label: {
                Label("Browse all models", systemImage: "square.stack.3d.up")
            }
            .accessibilityIdentifier("local.browse")
        }
    }

    private func row(_ entry: LocalModelEntry) -> some View {
        let state = hub.downloadState(for: entry.id)
        return HStack(spacing: 8) {
            Button { detail = entry } label: {
                // Fills the row so the button sits at the trailing edge, not right after the name.
                ModelRow(entry: entry, state: state).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            ModelGetAccessory(entry: entry, state: state, hub: hub)
        }
        .rowActions { actions.menu(entry, state: state) } delete: { actions.delete(entry, state: state) }
    }

    private var voiceSection: some View {
        Section {
            NavigationLink {
                VoiceModelsScreen()
            } label: {
                Label("Voice", systemImage: "waveform")
            }
            .accessibilityIdentifier("local.voice")
        } footer: {
            Text("Speech to text and text to speech. The System voices are always there.")
        }
    }
}

/// Where the catalog comes from, kept off the main page: most people never change it.
struct LocalModelsAdvancedScreen: View {
    let sourceCount: Int

    var body: some View {
        List {
            Section("Sources") {
                NavigationLink {
                    CatalogSourcesScreen()
                } label: {
                    LabeledContent("Catalog Sources", value: "\(sourceCount)")
                }
            }
        }
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The word that marks the default model. The star stays for favorites.
struct DefaultBadge: View {
    var body: some View {
        Text("Default").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Default model")
    }
}

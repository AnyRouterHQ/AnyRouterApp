import SwiftUI

struct ModelStorageScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var freeBytes: Int64?
    @State private var confirmsDeleteAll = false
    /// Shows a Delete button on every row.
    @State private var isEditing = false
    /// `voice`: the row is in the voice folder, so the voice hub deletes it.
    @State private var deleting: (item: StorageInventoryLogic.Item, voice: Bool)?

    private var hub: any ModelHubService { app.hub }
    private var device: String { DeviceName.current }
    private var items: [StorageInventoryLogic.Item] { hub.storageItems }
    private var voiceItems: [StorageInventoryLogic.Item] { app.voice.storageItems }
    private var unfinished: [StorageInventoryLogic.Item] { StorageInventoryLogic.unfinished(items + voiceItems) }
    private var installed: [LocalModelEntry] {
        LocalModelsLogic.installed(in: hub)
    }
    private var storage: LocalModelsLogic.Storage { LocalModelsLogic.storage(installed: installed) }

    var body: some View {
        List {
            Section {
                LabeledContent("Models", value: FitFormat.gigabytes(StorageInventoryLogic.totalBytes(items + voiceItems)))
                if let freeBytes {
                    LabeledContent("Free on device", value: FitFormat.gigabytes(freeBytes))
                }
            }
            if items.isEmpty && voiceItems.isEmpty {
                ContentUnavailableView("No Models Stored", systemImage: "internaldrive",
                                       description: Text("Downloaded models show here with their size."))
            } else {
                if !items.isEmpty {
                    Section("On This \(device)") {
                        ForEach(items) { row($0, voice: false) }
                    }
                }
                if !voiceItems.isEmpty {
                    Section("Voice") {
                        ForEach(voiceItems) { row($0, voice: true) }
                    }
                }
            }
            Section {
                LabeledContent("Unfinished downloads", value: FitFormat.gigabytes(StorageInventoryLogic.totalBytes(unfinished)))
                Button("Delete Unfinished Downloads", role: .destructive) {
                    Task {
                        await hub.deleteUnfinishedDownloads()
                        for item in StorageInventoryLogic.unfinished(voiceItems) { await app.voice.deleteStorageItem(item) }
                    }
                }
                .disabled(unfinished.isEmpty)
                .accessibilityIdentifier("storage.deleteUnfinished")
            } footer: {
                Text("Downloads that stopped part way. A download that is running now is kept.")
            }
            Section {
                Button("Delete All Models", role: .destructive) { confirmsDeleteAll = true }
                    .disabled(installed.isEmpty)
                    .accessibilityIdentifier("local.deleteAll")
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("storage.list")
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !items.isEmpty || !voiceItems.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(isEditing ? "Done" : "Edit") { withAnimation(reduceMotion ? nil : .default) { isEditing.toggle() } }
                        .accessibilityIdentifier("storage.edit")
                }
            }
        }
        .refreshable {
            await hub.reload()
            await app.voice.rescanStorage()
        }
        .confirmationDialog("Delete all models?", isPresented: $confirmsDeleteAll, titleVisibility: .visible) {
            Button("Delete All Models", role: .destructive) { Task { await hub.deleteAllModels() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(LocalModelsLogic.deleteAllMessage(storage, device: device))
        }
        .confirmationDialog(
            "Delete \(deleting?.item.name ?? "this")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { target in
            Button("Delete Files", role: .destructive) {
                Task {
                    if target.voice { await app.voice.deleteStorageItem(target.item) } else { await hub.deleteStorageItem(target.item) }
                }
            }
        } message: { target in
            Text(target.item.kind == .offCatalog
                ? "The files are removed from this \(device). The catalog no longer has this model, so you cannot download it again there."
                : "The files are removed from this \(device).")
        }
        .task {
            freeBytes = HubScreen.freeDiskBytes()
            await app.voice.rescanStorage()
        }
    }

    @ViewBuilder
    private func row(_ item: StorageInventoryLogic.Item, voice: Bool) -> some View {
        let label = LabeledContent {
            Text(FitFormat.gigabytes(item.bytes))
        } label: {
            Text(item.name)
            if let note = StorageInventoryLogic.note(item) { Text(note) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("storage.row.\(item.folders[0])")
        if item.isRunning {
            label
        } else {
            HStack(spacing: 8) {
                label
                if isEditing {
                    Button(role: .destructive) { deleting = (item, voice) } label: {
                        Label("Delete \(item.name)", systemImage: "trash").labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .rowActions {
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = (item, voice) }
            }
        }
    }
}

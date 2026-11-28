import Foundation
import Observation

/// Bridges the local model catalog and download manager (lane C) to the UI's `ModelHubService`.
@MainActor @Observable
final class LocalModelHub: ModelHubService {
    struct HubError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private(set) var catalog: [LocalModelEntry] = []
    private(set) var lastError: String?
    private(set) var remoteCatalogURL: String = ""
    private(set) var usesDevelopmentCatalog = false
    private(set) var memoryLimitNote: String?
    private(set) var catalogCheckedAt: Date?
    private(set) var storageItems: [StorageInventoryLogic.Item] = []
    private(set) var offCatalogModels: [LocalModelEntry] = []

    let downloads: ModelDownloadManager
    @ObservationIgnored private let service: CatalogService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let memory: @Sendable () -> DeviceMemory
    /// Whether the increased memory limit is signed into this install. Reads the executable: runs off the main actor.
    @ObservationIgnored private let entitlementSigned: @Sendable () -> Bool?
    /// Frees a model's weights after its files are deleted.
    @ObservationIgnored private let unloadModel: @Sendable (String) async -> Void
    /// Read at each reload, so every card of one list is judged against the same numbers.
    @ObservationIgnored private var deviceMemory: DeviceMemory
    @ObservationIgnored private var raw: [String: CatalogEntry] = [:]
    @ObservationIgnored private var browsed: [String: CatalogEntry] = [:]
    @ObservationIgnored private var restored = false

    init(downloads: ModelDownloadManager = ModelDownloadManager(),
         service: CatalogService = CatalogService(),
         defaults: UserDefaults = .standard,
         memory: @escaping @Sendable () -> DeviceMemory = { DeviceMemory.current(mappable: true) },
         entitlementSigned: @escaping @Sendable () -> Bool? = { MemoryEntitlement.isSignedForThisApp() },
         unloadModel: @escaping @Sendable (String) async -> Void = { _ in }) {
        self.downloads = downloads
        self.service = service
        self.defaults = defaults
        self.memory = memory
        self.entitlementSigned = entitlementSigned
        self.unloadModel = unloadModel
        self.deviceMemory = memory()
        downloads.backgroundCompletionHandler = {
            Task { @MainActor in AppDelegate.finishBackgroundEvents() }
        }
    }

    func reload() async {
        deviceMemory = memory()
        let signed = entitlementSigned
        memoryLimitNote = FitText.memoryLimitNote(entitlementSigned: await Task.detached(priority: .utility) { signed() }.value)
        if !restored {
            restored = true
            await downloads.restore()
            await removeLeftovers()
        }
        let settings = CatalogSettings.load(from: defaults)
        remoteCatalogURL = settings.remoteCatalogURL?.absoluteString ?? ""
        usesDevelopmentCatalog = settings.useDevelopmentCatalog
        catalogCheckedAt = await service.lastChecked()
        do {
            let entries = try await service.entries()
            let userIDs = Set(settings.userModels.map(\.id))
            // A photo add-on downloads like a model of its own: it is looked up by its id but never listed.
            let addOns = entries.compactMap(\.photoAddOn)
            raw = Dictionary((entries + addOns).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            downloads.refresh(entries: entries + addOns)
            // A deprecated model is hidden unless it is installed: it keeps working, with a note about its replacement.
            let familyNames = Dictionary(
                entries.compactMap { entry in entry.familyID.flatMap { id in entry.familyName.map { (id, $0) } } },
                uniquingKeysWith: { first, _ in first })
            catalog = entries
                .filter { $0.status == .current || downloads.state(for: $0) == .installed }
                .map { map($0, isUser: userIDs.contains($0.id), replacementName: $0.replacedBy.flatMap { familyNames[$0] }) }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        await rescan()
    }

    func refreshCatalog() async {
        // A failed or bad remote file must not break the hub: keep what is cached and bundled.
        _ = try? await service.refreshRemote()
        await reload()
    }

    var finishedDownloads: Int { downloads.finishedDownloads }

    func downloadState(for modelID: String) -> DownloadState {
        guard let entry = entry(modelID) else {
            return storageItems.contains { $0.id == modelID && $0.kind == .offCatalog } ? .installed : .notInstalled
        }
        let state = downloads.state(for: entry)
        switch state {
        case .notInstalled: return .notInstalled
        case .downloading: return .downloading(progress: state.fraction)
        case .paused: return .paused(progress: state.fraction)
        case .verifying: return .verifying
        case .installed: return .installed
        case .failed(let message): return .failed(message)
        }
    }

    func download(_ entry: LocalModelEntry) {
        guard let item = raw[entry.id] ?? browsed[entry.id] else { return }
        let known = raw[entry.id] != nil
        Task {
            if !known { await persist(adding: [item]) }
            await downloads.start(item)
        }
    }

    func addPhotoSupport(to modelID: String) {
        guard let model = raw[modelID], downloads.state(for: model) == .installed, let addOn = model.photoAddOn else { return }
        Task { await downloads.start(addOn) }
    }

    func pause(modelID: String) { if let e = entry(modelID) { downloads.pause(e) } }
    func resume(modelID: String) { if let e = entry(modelID) { downloads.resume(e) } }
    func cancel(modelID: String) { if let e = entry(modelID) { downloads.cancel(e) } }

    func delete(modelID: String) async {
        guard let entry = raw[modelID] else {
            // Gone from the catalog: the inventory knows its folders.
            if let item = storageItems.first(where: { $0.id == modelID }) { await deleteStorageItem(item) }
            return
        }
        // Files first: a chat that starts after this finds no model to load, and the unload below drops a load that
        // began before. Unloading first would let a chat load the model again before its files go.
        do {
            try downloads.delete(entry)
            if let addOn = entry.photoAddOn { try downloads.delete(addOn) }
            // A photo add-on only this model used, even one the catalog no longer names.
            for folder in storageItems.first(where: { $0.id == modelID })?.folders.dropFirst() ?? [] {
                try downloads.storage.delete(folder: folder)
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        await unloadModel(modelID)
        await rescan()
    }

    /// Deletes one row of the storage list from disk, whatever the catalog says. A running download is left alone.
    func deleteStorageItem(_ item: StorageInventoryLogic.Item) async {
        guard !item.isRunning else { return }
        if item.kind == .installed, item.source != nil, raw[item.id] != nil {
            await delete(modelID: item.id)
            return
        }
        do {
            if item.kind == .partial {
                // Through the download manager, so a paused job forgets its files instead of resuming into nothing.
                try downloads.delete(entryID: item.id)
                await downloads.finishDiscard(entryID: item.id)
            } else {
                for folder in item.folders { try downloads.storage.delete(folder: folder) }
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        if item.source != nil { await unloadModel(item.id) }
        await rescan()
    }

    func searchRepos(_ query: String) async throws -> [RepoHit] {
        async let gguf = service.search(query: query, format: .gguf)
        async let mlx = service.search(query: query, format: .mlx)
        let (g, m) = try await (gguf, mlx)
        let hits = g.map { RepoHit(repo: $0.id, source: .gguf, downloads: $0.downloads, likes: $0.likes) }
            + m.map { RepoHit(repo: $0.id, source: .mlx, downloads: $0.downloads, likes: $0.likes) }
        return hits.sorted { ($0.downloads ?? 0) > ($1.downloads ?? 0) }
    }

    func entries(for hit: RepoHit) async throws -> [LocalModelEntry] {
        deviceMemory = memory()
        let items = try await service.entries(forRepo: hit.repo, format: format(hit.source))
        for item in items where raw[item.id] == nil { browsed[item.id] = item }
        return items.map { map($0, isUser: false) }
    }

    func addRepo(_ hit: RepoHit) async throws {
        let items = try await service.entries(forRepo: hit.repo, format: format(hit.source))
        await persist(adding: items)
    }

    func removeUserModel(modelID: String) async {
        var settings = CatalogSettings.load(from: defaults)
        settings.remove(id: modelID)
        save(settings)
        await reload()
    }

    func setRemoteCatalogURL(_ text: String) async throws {
        var settings = CatalogSettings.load(from: defaults)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            settings.remoteCatalogURL = nil
        } else {
            guard let url = URL(string: trimmed), CatalogSettings.isAcceptableRemoteCatalogURL(url) else {
                throw HubError(message: "Enter an https URL.")
            }
            settings.remoteCatalogURL = url
        }
        try settings.save(to: defaults)
        _ = try await service.refreshRemote()
        await reload()
    }

    func setUsesDevelopmentCatalog(_ on: Bool) async {
        var settings = CatalogSettings.load(from: defaults)
        settings.useDevelopmentCatalog = on
        save(settings)
        await refreshCatalog()
    }

    // MARK: - Private

    private func entry(_ id: String) -> CatalogEntry? {
        raw[id] ?? browsed[id] ?? downloads.jobEntry(for: id)
    }

    /// Reads the models folder again: the storage list, and installed models the catalog no longer lists.
    private func rescan() async {
        downloads.refresh(entries: Array(raw.values))
        let storage = downloads.storage
        let folders = await Task.detached(priority: .utility) { storage.folders() }.value
        let running = Set(downloads.runningIDs.map(LocalModelStorage.directoryName(forEntryID:)))
        storageItems = StorageInventoryLogic.items(folders: folders, names: raw.mapValues(\.title), running: running)
        offCatalogModels = StorageInventoryLogic.offCatalogEntries(storageItems)
    }

    /// Once per launch, after `restore()`: drops what a cancelled or forgotten download left. Never a folder with a manifest.
    private func removeLeftovers() async {
        let storage = downloads.storage
        let active = Set(downloads.activeIDs.map(LocalModelStorage.directoryName(forEntryID:)))
        _ = await Task.detached(priority: .utility) { storage.removeLeftovers(running: active) }.value
    }

    private func persist(adding items: [CatalogEntry]) async {
        var settings = CatalogSettings.load(from: defaults)
        settings.add(items.map { var e = $0; e.origin = .user; return e })
        save(settings)
        await reload()
    }

    private func save(_ settings: CatalogSettings) {
        do {
            try settings.save(to: defaults)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func format(_ source: ModelSource) -> LocalModelFormat {
        source == .mlx ? .mlx : .gguf
    }

    private func map(_ entry: CatalogEntry, isUser: Bool, replacementName: String? = nil) -> LocalModelEntry {
        // A size sees photos only when it has a projector, this device has room for it, and an optional projector is installed.
        let roomForProjector = entry.vision != nil
            && entry.memoryProfile.map { FitPlanner.imageInput($0, memory: deviceMemory) != .wontFit } == true
        let addOn = entry.photoAddOn
        let acceptsImages = PhotoSupportLogic.readsPhotos(
            roomForProjector: roomForProjector, addOnInstalled: addOn.map { downloads.state(for: $0) == .installed })
        let capabilities = PhotoSupportLogic.capabilities(entry.capabilities, readsPhotos: acceptsImages)
        var tags = [entry.format == .mlx ? "mlx" : "gguf"]
        if let parameters = entry.parameters { tags.append(parameters) }
        if let quantization = entry.quantization { tags.append(quantization) }
        tags += capabilities.strings.filter { $0 != "chat" }
        var verdict = ModelFit.unknown
        var detail: FitDetail?
        if let profile = entry.memoryProfile {
            let estimate = FitPlanner.estimate(profile, memory: deviceMemory)
            var maxReply = FitPlanner.maxReply(forContext: estimate.context)
            switch estimate.verdict {
            case .runsWell: verdict = .fits
            case .tight(_, let reply), .streamed(_, let reply):
                verdict = .tight
                maxReply = reply
            case .wontFit: verdict = .wontFit
            }
            detail = FitDetail(
                verdict: verdict, neededBytes: estimate.totalBytes, budgetBytes: estimate.deviceBudgetBytes,
                context: estimate.context, maxReply: maxReply, streamsFromStorage: estimate.streamsFromStorage,
                isEstimate: estimate.isEstimated, acceptsImages: acceptsImages,
                streamsWithRAMGigabytes: estimate.streamsOn?.rawValue,
                mappableBytes: estimate.cannotMap ? deviceMemory.mappableBytes : nil)
        }
        let installed = downloads.state(for: entry) == .installed
        var unavailable: String?
        if entry.format == .mlx, case .unavailable(let reason) = MLXEngine.availability { unavailable = reason }
        return LocalModelEntry(
            descriptor: ModelDescriptor(
                id: entry.id,
                source: entry.format == .mlx ? .mlx : .gguf,
                displayName: entry.title,
                contextLength: entry.contextLength,
                capabilities: capabilities,
                sizeBytes: entry.sizeBytes,
                isInstalled: installed
            ),
            summary: entry.summary ?? entry.repo,
            tags: tags,
            fit: verdict,
            isUserAdded: isUser,
            unavailableReason: unavailable,
            badges: entry.badges.map { ModelBadge(label: $0.label, tone: ModelBadge.Tone(rawValue: $0.tone ?? "") ?? .neutral) },
            fitDetail: detail,
            isOnboarding: entry.isOnboarding,
            isRecommended: entry.recommended,
            familyID: entry.familyID,
            familyName: entry.familyName,
            publisher: entry.publisher,
            logo: entry.iconKey,
            website: entry.website,
            parameters: entry.parameters,
            parameterBillions: FamilyLogic.billions(of: entry.parameters),
            quantization: entry.quantization,
            releasedAt: entry.updatedAt ?? entry.createdAt,
            isDeprecated: entry.status == .deprecated,
            replacementName: replacementName,
            repo: entry.repo,
            revision: entry.revision,
            photoAddOn: roomForProjector ? addOn.map { PhotoAddOn(id: $0.id, sizeBytes: $0.sizeBytes) } : nil
        )
    }
}

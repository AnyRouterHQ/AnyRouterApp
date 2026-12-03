import Foundation
import Observation

enum ModelFit: Sendable, Equatable {
    case fits, tight, wontFit, unknown
}

enum DownloadState: Sendable, Equatable {
    case notInstalled
    /// `progress` is 0...1, or nil while the size is not known yet.
    case downloading(progress: Double?)
    case paused(progress: Double?)
    case verifying
    case installed
    case failed(String)

    var isActive: Bool {
        switch self {
        case .downloading, .paused, .verifying: true
        default: false
        }
    }
}

struct ModelBadge: Hashable, Sendable {
    enum Tone: String, Sendable { case neutral, info, success, warning }
    var label: String
    var tone: Tone = .neutral
}

struct FitDetail: Hashable, Sendable {
    /// `.fits` runs well, `.tight` loads with a shorter context, `.wontFit` does not load.
    var verdict: ModelFit
    var neededBytes: Int64
    var budgetBytes: Int64
    var context: Int
    var maxReply: Int
    /// Only the experts in use stay in RAM; the file is read from storage as needed.
    var streamsFromStorage: Bool
    /// The numbers come from a guess at the model's shape, not its metadata.
    var isEstimate: Bool
    var acceptsImages = false
    /// Set when the model does not fit here but streams on a device with this much RAM, in GB.
    var streamsWithRAMGigabytes: Int? = nil
    /// Set when the file is bigger than the address space this install can map in one piece: how much it can map.
    var mappableBytes: Int64? = nil
}

/// Photo support a model offers as a separate download. `id` is the add-on's own id: its state and its pause, resume,
/// cancel and remove go through the hub's usual calls with that id.
struct PhotoAddOn: Hashable, Sendable {
    var id: String
    var sizeBytes: Int64?
}

struct LocalModelEntry: Identifiable, Hashable, Sendable {
    var descriptor: ModelDescriptor
    var summary: String
    var tags: [String]
    var fit: ModelFit
    var isUserAdded: Bool
    /// Why this model cannot run on this device (for example MLX in the Simulator). Nil when it can.
    var unavailableReason: String? = nil
    var badges: [ModelBadge] = []
    var fitDetail: FitDetail? = nil
    var isOnboarding = false
    var isRecommended = false
    var familyID: String? = nil
    var familyName: String? = nil
    var publisher: String? = nil
    var logo: String? = nil
    var website: String? = nil
    /// "4B", "E2B": what this size is called, and how big it is for sorting (0.7 for "700M").
    var parameters: String? = nil
    var parameterBillions: Double? = nil
    var quantization: String? = nil
    var releasedAt: String? = nil
    /// Hidden from browsing and recommendations. Installed copies keep working and say what replaces them.
    var isDeprecated = false
    var replacementName: String? = nil
    /// Hugging Face repo (`org/name`), empty when unknown, and the commit or branch it downloads from. Nil revision means `main`.
    var repo = ""
    var revision: String? = nil
    var photoAddOn: PhotoAddOn? = nil
    /// Installed, but its catalog entry is gone. It still loads from its manifest and Delete works from disk.
    var isOffCatalog = false
    var id: String { descriptor.id }
}

struct LocalModelFamily: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var publisher: String
    var logo: String
    var summary: String
    var website: String?
    /// Catalog tags: "thinking", "vision", "audio", "tools", "code", "multilingual".
    var tags: [String]
    var badges: [String]
    var variants: [LocalModelEntry]
}

struct RepoHit: Identifiable, Hashable, Sendable {
    var repo: String
    var source: ModelSource
    var downloads: Int?
    var likes: Int?
    var id: String { "\(source.rawValue)/\(repo)" }
}

@MainActor
protocol ModelHubService: AnyObject {
    var catalog: [LocalModelEntry] { get }
    var lastError: String? { get }
    var remoteCatalogURL: String { get }
    var usesDevelopmentCatalog: Bool { get }
    /// One line for Local Models when this install has the standard memory limit (the increased limit is not signed in),
    /// else nil. Sideloaded builds re-signed with a free Apple ID lose it.
    var memoryLimitNote: String? { get }
    var catalogCheckedAt: Date? { get }

    /// Fetches the shared catalog (cached with an ETag) and reloads. Never throws: a failed fetch keeps the cached list.
    func refreshCatalog() async
    func setUsesDevelopmentCatalog(_ on: Bool) async
    func reload() async
    func downloadState(for modelID: String) -> DownloadState
    var finishedDownloads: Int { get }
    func download(_ entry: LocalModelEntry)
    func pause(modelID: String)
    func resume(modelID: String)
    func cancel(modelID: String)
    func delete(modelID: String) async
    /// Starts the download of an installed model's photo add-on (`LocalModelEntry.photoAddOn`). Its state, pause,
    /// resume, cancel and removal use `downloadState(for:)`, `resume`, `cancel` and `delete` with the add-on's id.
    func addPhotoSupport(to modelID: String)

    var storageItems: [StorageInventoryLogic.Item] { get }
    var offCatalogModels: [LocalModelEntry] { get }
    func deleteStorageItem(_ item: StorageInventoryLogic.Item) async

    func searchRepos(_ query: String) async throws -> [RepoHit]
    func entries(for hit: RepoHit) async throws -> [LocalModelEntry]
    func addRepo(_ hit: RepoHit) async throws
    func removeUserModel(modelID: String) async
    /// Empty text clears the remote catalog.
    func setRemoteCatalogURL(_ text: String) async throws
}

extension ModelHubService {
    var finishedDownloads: Int { 0 }

    func addPhotoSupport(to modelID: String) {}

    var catalogCheckedAt: Date? { nil }

    var storageItems: [StorageInventoryLogic.Item] { [] }
    var offCatalogModels: [LocalModelEntry] { [] }
    func deleteStorageItem(_ item: StorageInventoryLogic.Item) async {}

    func deleteUnfinishedDownloads() async {
        for item in StorageInventoryLogic.unfinished(storageItems) { await deleteStorageItem(item) }
    }

    /// Deletes every installed model, one at a time. A model that fails to delete leaves `lastError` set and the rest still go.
    func deleteAllModels() async {
        for entry in catalog + offCatalogModels where downloadState(for: entry.id) == .installed {
            await delete(modelID: entry.id)
        }
    }

    func removeUserModels(_ ids: [String]) async {
        for id in ids { await removeUserModel(modelID: id) }
    }

    var families: [LocalModelFamily] { FamilyLogic.families(from: catalog) }
    var ungroupedModels: [LocalModelEntry] { FamilyLogic.ungrouped(catalog) }
}

@MainActor @Observable
final class EmptyModelHubService: ModelHubService {
    var catalog: [LocalModelEntry] = []
    var lastError: String?
    var remoteCatalogURL: String = ""
    var usesDevelopmentCatalog = false
    var memoryLimitNote: String?

    func refreshCatalog() async {}
    func setUsesDevelopmentCatalog(_ on: Bool) async { usesDevelopmentCatalog = on }
    func reload() async {}
    func downloadState(for modelID: String) -> DownloadState { .notInstalled }
    func download(_ entry: LocalModelEntry) {}
    func pause(modelID: String) {}
    func resume(modelID: String) {}
    func cancel(modelID: String) {}
    func delete(modelID: String) async {}
    func searchRepos(_ query: String) async throws -> [RepoHit] { [] }
    func entries(for hit: RepoHit) async throws -> [LocalModelEntry] { [] }
    func addRepo(_ hit: RepoHit) async throws {}
    func removeUserModel(modelID: String) async {}
    func setRemoteCatalogURL(_ text: String) async throws { remoteCatalogURL = text }
}

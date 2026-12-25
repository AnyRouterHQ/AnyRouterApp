import Foundation

/// What the On-Device Models screen shows, with no UI: which models are installed, which ones to feature, and what they all
/// cost in storage. The fit estimate ranks and labels models; it never hides one.
enum LocalModelsLogic {
    static let disclaimer = "On-device models can give inaccurate or incomplete answers. Double-check important information. Models are provided by their publishers through Hugging Face."

    static func installed(_ catalog: [LocalModelEntry], state: (String) -> DownloadState) -> [LocalModelEntry] {
        catalog.filter { state($0.id) == .installed }
            .sorted { $0.descriptor.displayName.localizedCaseInsensitiveCompare($1.descriptor.displayName) == .orderedAscending }
    }

    /// Catalog models on disk plus models whose catalog entry is gone: those still load and can be deleted.
    @MainActor
    static func installed(in hub: any ModelHubService) -> [LocalModelEntry] {
        installed(hub.catalog + hub.offCatalogModels, state: { hub.downloadState(for: $0) })
    }

    struct Storage: Equatable {
        var modelCount: Int
        var usedBytes: Int64
    }

    static func storage(installed: [LocalModelEntry]) -> Storage {
        Storage(
            modelCount: installed.count,
            usedBytes: installed.reduce(0) { $0 + max(0, $1.descriptor.sizeBytes ?? 0) })
    }

    /// The best size of each family for this device, top picks first, without what is on the device or on its way
    /// there: those have their own sections.
    /// An experimental family is never a pick: its first size follows the picks, outside the limit, whatever the estimate
    /// says (the row says "May not load" where it may not), unless the engine cannot run it here at all.
    static func featured(families: [LocalModelFamily], state: (String) -> DownloadState, limit: Int = 5) -> [LocalModelEntry] {
        let (experimental, regular) = (families.filter(FamilyLogic.isExperimental), families.filter { !FamilyLogic.isExperimental($0) })
        let ranked = FamilyLogic.recommendedEntries(from: regular, limit: regular.count)
        let picks = ranked.filter { state($0.id).isOffered }.prefix(max(0, limit))
        let tries = experimental.compactMap { family in
            family.variants.first { $0.unavailableReason == nil && state($0.id).isOffered }
        }
        return Array(picks) + tries
    }

    static func deleteAllMessage(_ storage: Storage, device: String) -> String {
        let noun = storage.modelCount == 1 ? "model" : "models"
        return "This removes \(storage.modelCount) \(noun) (\(FitFormat.gigabytes(storage.usedBytes))) from this \(device). You can download them again later."
    }

    static func appleStatus(_ model: ModelDescriptor) -> String {
        if model.isInstalled { return "Available · Built in" }
        return model.summary.map { "Not available · \($0)" } ?? "Not available on this device"
    }
}

private extension DownloadState {
    /// Not on the device and not on its way there.
    var isOffered: Bool { self != .installed && !isActive }
}

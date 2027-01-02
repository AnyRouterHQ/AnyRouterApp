import Foundation
import Observation

@MainActor @Observable
final class ModelStore {
    private static let selectedKey = "models.selectedID"
    static let cloudListKey = "models.cloudListCache"

    @ObservationIgnored private let registry: ModelRegistry
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let telemetry: any Telemetry

    private(set) var models: [ModelDescriptor] = []
    /// The cloud catalog by kind (decision models for the Decisions apps, and the rest). Only `models` feeds the chat,
    /// so the chat never offers another kind.
    private(set) var listsByKind: [ModelKind: [ModelDescriptor]] = [:]
    private(set) var kindLoadFailure: String?
    @ObservationIgnored var catalogSource: (any ModelCatalogSource)?
    private(set) var isLoading = false
    /// Why an engine's list could not be loaded, by source, from its latest answer. Cleared when it answers again.
    /// The models it listed before stay in `models`, so a failed refresh never empties a list that was fine.
    private(set) var loadFailures: [ModelSource: String] = [:]
    @ObservationIgnored private var listsBySource: [ModelSource: [ModelDescriptor]] = [:]
    /// What the defaults hold. The list seldom changes, so most refreshes write nothing.
    @ObservationIgnored private var savedCloudList: [ModelDescriptor]?
    @ObservationIgnored private let onLoadFailure: ((ModelSource, String) -> Void)?
    private(set) var hasLoaded = false
    private(set) var weeklyUsage: [String: ModelUsage] = [:]
    private(set) var usageRank: [String: Int] = [:]
    private var selectedID: String?
    private(set) var cloudPrefs = CloudModelPrefs()
    @ObservationIgnored private let usageSource: (any WeeklyUsageSource)?
    @ObservationIgnored private let usageCache: WeeklyUsageCache

    init(
        registry: ModelRegistry, defaults: UserDefaults = .standard, telemetry: any Telemetry = NoopTelemetry(),
        usage: (any WeeklyUsageSource)? = nil, onLoadFailure: ((ModelSource, String) -> Void)? = nil
    ) {
        self.onLoadFailure = onLoadFailure
        self.registry = registry
        self.defaults = defaults
        self.telemetry = telemetry
        self.usageSource = usage
        self.usageCache = WeeklyUsageCache(defaults: defaults)
        self.selectedID = defaults.string(forKey: Self.selectedKey)
        self.cloudPrefs = CloudModelPrefs.load(from: defaults)
        apply(usageCache.load())
        // Stale while revalidating: the last cloud list shows at once, the first refresh replaces it.
        if let data = defaults.data(forKey: Self.cloudListKey),
           let cloud = try? JSONDecoder().decode([ModelDescriptor].self, from: data) {
            listsBySource[.anyrouter] = cloud
            savedCloudList = cloud
            models = cloud
        }
        Perf.beginModels()
    }

    struct Resolution: Equatable {
        var model: ModelDescriptor?
        var preferredUnavailable: Bool
    }

    var selected: ModelDescriptor? {
        DefaultModelPolicy.resolve(saved: selectedID, models: models)
    }

    var defaultNote: String? {
        hasLoaded ? DefaultModelPolicy.fallbackNote(saved: selectedID, models: models) : nil
    }

    func resolve(preferred: String?) -> Resolution {
        guard let preferred else { return Resolution(model: selected, preferredUnavailable: false) }
        if let match = models.first(where: { $0.id == preferred && $0.isInstalled }) {
            return Resolution(model: match, preferredUnavailable: false)
        }
        return Resolution(model: selected, preferredUnavailable: hasLoaded)
    }

    func refresh() async {
        isLoading = true
        // Each engine's models appear as soon as it answers, so a slow cloud list never keeps Apple and local models waiting.
        // An engine that has not answered yet, or failed, keeps the models it listed before.
        for await listing in registry.modelListings() {
            listsBySource.merge(listing.lists.mapValues { $0[.chat] ?? [] }) { _, new in new }
            if let cloud = listing.lists[.anyrouter] { show(cloud) }
            let previous = loadFailures
            loadFailures = previous.filter { listing.lists[$0.key] == nil }.merging(listing.failures) { _, new in new }
            kindLoadFailure = loadFailures[.anyrouter]
            for (source, message) in listing.failures where previous[source] != message { onLoadFailure?(source, message) }
            let listed = listing.order.flatMap { listsBySource[$0] ?? [] }
            if models != listed { models = listed }
            if models.contains(where: \.isInstalled) { Perf.endModels() }
        }
        isLoading = false
        hasLoaded = true
        await saveCloudList()
        await refreshWeeklyUsage()
    }

    private func show(_ kinds: [ModelKind: [ModelDescriptor]]) {
        if listsByKind != kinds { listsByKind = kinds }
    }

    /// Hundreds of models take longer to encode than a frame lasts, so that is not done on the main actor.
    private func saveCloudList() async {
        guard let cloud = listsBySource[.anyrouter], cloud != savedCloudList else { return }
        let data = await Task.detached { try? JSONEncoder().encode(cloud) }.value
        // Signed out meanwhile: the list of that account must not come back.
        guard listsBySource[.anyrouter] == cloud else { return }
        defaults.set(data, forKey: Self.cloudListKey)
        savedCloudList = cloud
    }

    /// The kinds without a whole refresh, for a screen that opens before one has answered.
    func refreshKinds() async {
        guard let catalogSource else { return }
        do {
            show(try await catalogSource.modelsByKind())
            kindLoadFailure = nil
        } catch {
            kindLoadFailure = error.localizedDescription
        }
    }

    func models(of kind: ModelKind) -> [ModelDescriptor] {
        if kind == .chat { return models }
        if let list = listsByKind[kind] { return list }
        return []
    }

    /// Signed out or refused (401): the cached cloud list goes, and the next refresh lists what a signed-out person sees.
    func forgetCloudList() {
        defaults.removeObject(forKey: Self.cloudListKey)
        listsBySource[.anyrouter] = nil
        savedCloudList = nil
        models.removeAll { $0.source == .anyrouter }
        listsByKind = [:]
    }

    private func apply(_ usage: [ModelUsage]) {
        weeklyUsage = Dictionary(usage.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        usageRank = Dictionary(usage.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Fetches the weekly usage at most every 6 hours. A failure keeps the cached usage.
    func refreshWeeklyUsage(now: Date = Date()) async {
        guard let usageSource, !usageCache.isFresh(now: now) else { return }
        guard let usage = try? await usageSource.fetchWeeklyUsage(), !usage.isEmpty else { return }
        usageCache.save(usage, at: now)
        apply(usage)
    }

    func select(_ model: ModelDescriptor) {
        selectedID = model.id
        defaults.set(model.id, forKey: Self.selectedKey)
        telemetry.track(.modelSelected(source: model.source))
    }

    func toggleStar(_ model: ModelDescriptor) { updatePrefs { $0.toggleStar(model.wireID) } }
    func hide(_ model: ModelDescriptor) { updatePrefs { $0.hide(model.wireID) } }
    func unhide(_ model: ModelDescriptor) { updatePrefs { $0.unhide(model.wireID) } }

    private func updatePrefs(_ change: (inout CloudModelPrefs) -> Void) {
        var prefs = cloudPrefs
        change(&prefs)
        cloudPrefs = prefs
        prefs.save(to: defaults)
    }

    func select(modelID: String?) {
        guard let modelID, let model = models.first(where: { $0.id == modelID && $0.isInstalled }) else { return }
        select(model)
    }
}

import Foundation

/// The scopes of the picker: what answers on a server (AnyRouter, and Apple's Private Cloud Compute), the model of the
/// system, and the downloaded ones.
enum PickerTab: String, CaseIterable, Identifiable {
    case cloud, onDevice, local

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cloud: "Cloud"
        case .onDevice: "On-device"
        case .local: "Local"
        }
    }

    /// By id, not by source: both Apple models have one source, and only one of them stays on the device.
    static func of(_ modelID: String) -> PickerTab? {
        if modelID == ApplePCCLogic.modelID { return .cloud }
        switch AgentRunnerLogic.source(of: modelID) {
        case .anyrouter: return .cloud
        case .apple: return .onDevice
        case .gguf, .mlx: return .local
        case nil: return nil
        }
    }

    /// The scope that holds the model in use. With none, nothing can answer yet, and
    /// Cloud starts with the sign-in row.
    static func opening(currentID: String?, allowsLocal: Bool) -> PickerTab {
        guard allowsLocal else { return .cloud }
        return currentID.flatMap(of) ?? .cloud
    }
}

enum PickerSort: String, CaseIterable, Identifiable {
    case topUsage, newest, cheapest, free, name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .topUsage: "Top this week"
        case .newest: "Newest"
        case .cheapest: "Cheapest"
        case .free: "Free"
        case .name: "Name"
        }
    }
}

struct CloudList: Equatable {
    var topPicks: [ModelDescriptor]
    var rest: [ModelDescriptor]
    var starred: [ModelDescriptor] = []
    var current: ModelDescriptor? = nil
    var moreCount = 0
    var isShort = false

    var isEmpty: Bool { starred.isEmpty && topPicks.isEmpty && rest.isEmpty && current == nil }
}

enum CloudListLogic {
    static let topCount = 10

    static func arrange(
        models: [ModelDescriptor], query: String, sort: PickerSort,
        usageRank: [String: Int], showUnusable: Bool, picks: [ModelDescriptor] = [],
        filter: ModelFilter = ModelFilter(), prefs: CloudModelPrefs = CloudModelPrefs(),
        currentID: String? = nil, short: Bool = false, signedIn: Bool = true
    ) -> CloudList {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let searching = !needle.isEmpty
        var candidates = models.filter { model in
            guard model.source == .anyrouter else { return false }
            if signedIn {
                // "Hide needs-key models" does not apply to a search, so a search still finds them.
                let showLocked = showUnusable && (!filter.hideNeedsKey || searching)
                if !showLocked && !model.isInstalled { return false }
            } else if let availability = model.cloud?.availability, availability != .usable {
                // Signed out nothing is installed. The catalog is public, so every model that can be routed at all is listed.
                return false
            }
            if sort == .free && model.cloud?.pricing.isFree != true { return false }
            return isListed(model, needle: needle, filter: filter, prefs: prefs)
        }
        candidates.sort { lhs, rhs in
            if lhs.isInstalled != rhs.isInstalled { return lhs.isInstalled }
            return precedes(lhs, rhs, sort: sort, usageRank: usageRank)
        }
        let starred = searching ? [] : prefs.starred.compactMap { wire in candidates.first { $0.wireID == wire && $0.isInstalled } }
        let starredIDs = Set(starred.map(\.id))
        if short && !searching {
            return shortList(models: models, candidates: candidates, starred: starred, usageRank: usageRank, currentID: currentID)
        }
        let topPicks = searching ? [] : picks.filter { pick in
            !starredIDs.contains(pick.id) && candidates.contains { $0.id == pick.id }
        }
        let shownIDs = starredIDs.union(topPicks.map(\.id))
        return CloudList(topPicks: topPicks, rest: candidates.filter { !shownIDs.contains($0.id) }, starred: starred)
    }

    /// The free models of the "All models" rows, lifted into their own section above it (design Direction A, DA3).
    /// Not while searching, in the short list, or when the sort already is Free: there it would only split one list.
    static func splitFree(_ rest: [ModelDescriptor], sort: PickerSort, searching: Bool, isShort: Bool)
        -> (free: [ModelDescriptor], others: [ModelDescriptor]) {
        guard !searching, !isShort, sort != .free else { return ([], rest) }
        let free = rest.filter { $0.cloud?.pricing.isFree == true }
        return (free, rest.filter { $0.cloud?.pricing.isFree != true })
    }

    /// The part of the list rules that does not depend on availability or sort. `needle` is already trimmed.
    static func isListed(_ model: ModelDescriptor, needle: String, filter: ModelFilter, prefs: CloudModelPrefs) -> Bool {
        let searching = !needle.isEmpty
        var filter = filter
        // Apple's server model is free and has no price data, so the price filters do not hide it.
        if model.source == .apple { (filter.freeOnly, filter.maxInputPrice) = (false, .any) }
        if !filter.matches(model) { return false }
        // A hidden model stays out of the lists. A search still finds it, so it can be brought back.
        if !searching && prefs.isHidden(model) { return false }
        if searching { return ModelPickerLogic.matches(model, needle) }
        return model.id != ModelDescriptor.byokRouterID
    }

    private static func shortList(
        models: [ModelDescriptor], candidates: [ModelDescriptor], starred: [ModelDescriptor],
        usageRank: [String: Int], currentID: String?
    ) -> CloudList {
        let starredIDs = Set(starred.map(\.id))
        // Before the first usage fetch lands nothing is ranked, so the list falls back to the chosen order.
        let ranked = candidates.filter { usageRank[$0.wireID] != nil }
        let top = Array((ranked.isEmpty ? candidates : ranked).prefix(topCount))
        let rest = top.filter { !starredIDs.contains($0.id) }
        let listed = starredIDs.union(top.map(\.id))
        let current = models.first { $0.id == currentID && $0.source == .anyrouter && $0.isInstalled && !listed.contains($0.id) }
        let more = candidates.filter { !listed.contains($0.id) && $0.id != current?.id }
        return CloudList(
            topPicks: [], rest: rest, starred: starred, current: current,
            moreCount: more.count, isShort: true)
    }

    /// The weekly usage a row shows. Only "Top this week" shows it, because only there the rows follow that ranking.
    static func rowUsage(of model: ModelDescriptor, sort: PickerSort, in usage: [String: ModelUsage]) -> ModelUsage? {
        sort == .topUsage ? usage[model.wireID] : nil
    }

    private static func precedes(_ a: ModelDescriptor, _ b: ModelDescriptor, sort: PickerSort, usageRank: [String: Int]) -> Bool {
        func byName() -> Bool { a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending }
        func byUsage() -> Bool? {
            switch (usageRank[a.wireID], usageRank[b.wireID]) {
            case let (x?, y?): return x == y ? nil : x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return nil
            }
        }
        switch sort {
        case .topUsage, .free:
            return byUsage() ?? byName()
        case .name:
            return byName()
        case .newest:
            switch (a.cloud?.created, b.cloud?.created) {
            case let (x?, y?): return x == y ? byName() : x > y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return byName()
            }
        case .cheapest:
            let (x, y) = (a.cloud?.pricing, b.cloud?.pricing)
            func key(_ p: CloudPricing?) -> (Decimal, Decimal)? {
                guard let p, let out = p.output, let input = p.input else { return nil }
                return (out, input)
            }
            switch (key(x), key(y)) {
            case let (l?, r?): return l == r ? byName() : (l.0 != r.0 ? l.0 < r.0 : l.1 < r.1)
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return byName()
            }
        }
    }
}

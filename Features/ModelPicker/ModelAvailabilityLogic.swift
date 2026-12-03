import Foundation

enum ModelUnavailableReason: Equatable, Sendable {
    case signIn
    case outOfCredits
    case needsKey(provider: String)
    case noRoute
    case disabled
    /// The engine cannot run it here (Apple Intelligence off, MLX in the Simulator). The note is the engine's own words.
    case unsupportedHere(String?)

    enum Fix: Equatable, Sendable {
        case signIn, addKey

        var title: String {
            switch self {
            case .signIn: "Sign in"
            case .addKey: "Add key"
            }
        }
    }

    var fix: Fix? {
        switch self {
        case .signIn: .signIn
        case .needsKey: .addKey
        // No fix while credits are sold only on the web (App Review 3.1.1). An in-app purchase top-up goes here (PLAN.md).
        case .outOfCredits, .noRoute, .disabled, .unsupportedHere: nil
        }
    }

    func text(device: String) -> String {
        switch self {
        case .signIn: return "Sign in to use"
        case .outOfCredits: return "Out of credits"
        case .needsKey(let provider): return "Add your own key (BYOK) for \(provider)"
        case .noRoute: return "No provider is serving it right now"
        case .disabled: return "Turned off"
        case .unsupportedHere(let note):
            if let note { return note }
            return "Not available on this device"
        }
    }

    fileprivate var rank: Int {
        switch self {
        case .signIn: 0
        case .outOfCredits: 1
        case .needsKey: 2
        case .noRoute: 3
        case .disabled: 4
        case .unsupportedHere: 5
        }
    }
}

struct PickerUnavailableModel: Identifiable, Equatable, Sendable {
    var model: ModelDescriptor
    var reason: ModelUnavailableReason

    var id: String { model.id }
}

struct ModelAvailability: Equatable, Sendable {
    var available: [ModelDescriptor] = []
    var unavailable: [PickerUnavailableModel] = []
}

enum ModelAvailabilityLogic {
    /// `engineNote` is the engine's reason a local model cannot run here. The fit estimate is never a reason: the phone is
    /// the evidence, so a model that may not fit stays pickable and says so on its row (`FitText.badge`).
    static func reason(
        for model: ModelDescriptor, signedIn: Bool, summary: AccountSummary? = nil, engineNote: String? = nil
    ) -> ModelUnavailableReason? {
        switch model.source {
        case .anyrouter:
            return cloudReason(model, signedIn: signedIn, summary: summary)
        case .apple:
            return model.isInstalled ? nil : .unsupportedHere(model.summary)
        case .gguf, .mlx:
            // Not on the device is not a reason here: Browse models is the way to a download (operator, 2026-11-28).
            if let engineNote { return .unsupportedHere(engineNote) }
            return model.isInstalled ? nil : .unsupportedHere(nil)
        }
    }

    static func partition(
        _ models: [ModelDescriptor], signedIn: Bool, summary: AccountSummary? = nil,
        engineNote: (ModelDescriptor) -> String? = { _ in nil }
    ) -> ModelAvailability {
        var result = ModelAvailability()
        for model in models {
            let why = reason(for: model, signedIn: signedIn, summary: summary, engineNote: engineNote(model))
            if let why { result.unavailable.append(PickerUnavailableModel(model: model, reason: why)) } else { result.available.append(model) }
        }
        result.unavailable.sort { lhs, rhs in
            if lhs.reason.rank != rhs.reason.rank { return lhs.reason.rank < rhs.reason.rank }
            return lhs.model.displayName.localizedCaseInsensitiveCompare(rhs.model.displayName) == .orderedAscending
        }
        return result
    }

    private static func cloudReason(_ model: ModelDescriptor, signedIn: Bool, summary: AccountSummary?) -> ModelUnavailableReason? {
        switch model.cloud?.availability {
        case .noRoute: return .noRoute
        case .disabled: return .disabled
        case .needsKey: return signedIn ? .needsKey(provider: providerName(model)) : .signIn
        case .usable, nil: break
        }
        if !signedIn { return .signIn }
        if !model.isInstalled { return .noRoute }
        return isOutOfCredits(model, summary: summary) ? .outOfCredits : nil
    }

    private static func isOutOfCredits(_ model: ModelDescriptor, summary: AccountSummary?) -> Bool {
        guard let credits = summary?.credits, credits.balance <= 0 else { return false }
        if let pricing = model.cloud?.pricing, pricing.isFree || pricing.billing == .byok { return false }
        if let free = summary?.freeRequests, free.remaining > 0 { return false }
        return true
    }

    private static func providerName(_ model: ModelDescriptor) -> String {
        if let name = model.cloud?.providerName { return name }
        if let slug = model.cloudProvider { return ModelPickerLogic.providerTitle(slug) }
        return "this provider"
    }
}

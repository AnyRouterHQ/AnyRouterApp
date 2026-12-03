import Foundation

/// What a model must do to be listed in the picker. The chat takes every chat model; a mini app narrows the list, and
/// a model that does not meet it is hidden, not dimmed.
struct ModelRequirement: Equatable, Sendable {
    /// The kinds that may be picked, in display order. The first is the one the picker opens on.
    var kinds: [ModelKind]
    /// Every listed model must read all of these (a photo is attached, so `.image`).
    var requiredInputs: Set<Modality> = []

    static let chat = ModelRequirement(kinds: [.chat])

    static func decision(requiredInputs: Set<Modality> = []) -> ModelRequirement {
        ModelRequirement(kinds: [.decision], requiredInputs: requiredInputs)
    }

    /// Only chat models run on the device, so a requirement without chat lists no local model.
    var allowsLocal: Bool { kinds.contains(.chat) }

    /// The models of `kind` that meet the requirement, usable or not, in list order. A kind it does not allow lists none.
    func models(_ lists: [ModelKind: [ModelDescriptor]], kind: ModelKind) -> [ModelDescriptor] {
        guard kinds.contains(kind), let listed = lists[kind] else { return [] }
        return listed.filter(accepts)
    }

    /// A model whose inputs are unknown (local and Apple models, lists cached by older builds) meets an image
    /// requirement by its `vision` capability, and no other requirement.
    func accepts(_ model: ModelDescriptor) -> Bool {
        if let inputs = model.inputModalities { return requiredInputs.isSubset(of: inputs) }
        let known: Set<Modality> = model.capabilities.contains(.vision) ? [.image] : []
        return requiredInputs.isSubset(of: known)
    }
}

extension ModelStore {
    /// The models the picker and a mini app consider for `requirement`, of `kind` (the requirement's first kind when nil).
    func listed(for requirement: ModelRequirement, kind: ModelKind? = nil) -> [ModelDescriptor] {
        guard let kind else { return listed(for: requirement, kind: requirement.kinds[0]) }
        return requirement.models([kind: models(of: kind)], kind: kind)
    }
}

/// Which model a mini app runs.
enum MiniAppModelChoice {
    /// The first of `ids` (wire ids: the person's pick, then the app's preferred and fallback models) that is in
    /// `candidates` and usable now, else the first usable candidate. Usable means signed in for a cloud model and
    /// downloaded for a local one (`isInstalled`). `candidates` already meet the app's requirement, so a photo leaves
    /// out every model that cannot read it. Nil when nothing can run the app.
    static func choose(_ ids: [String?], from candidates: [ModelDescriptor]) -> ModelDescriptor? {
        let usable = candidates.filter(\.isInstalled)
        for id in ids.compactMap({ $0 }) {
            if let match = usable.first(where: { $0.wireID == id }) { return match }
        }
        return usable.first
    }
}

/// The model the person picked in each mini app, by app key, as a wire id. Kept apart from the chat's default model.
struct MiniAppModelPicks {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func pick(for app: String) -> String? { defaults.string(forKey: key(app)) }

    func remember(_ model: ModelDescriptor, for app: String) { defaults.set(model.wireID, forKey: key(app)) }

    private func key(_ app: String) -> String { "miniApps.model.\(app)" }
}

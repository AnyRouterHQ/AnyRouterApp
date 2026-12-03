import Foundation

enum CloudTapAction: Equatable {
    case select, signIn, explainKey, ignore
}

enum CloudSignInOutcome: Equatable {
    case selected(ModelDescriptor)
    case signedInOnly
    case stillSignedOut
}

enum CloudSignInLogic {
    static func tap(_ model: ModelDescriptor, signedIn: Bool) -> CloudTapAction {
        if model.source == .anyrouter && !signedIn { return .signIn }
        if model.isInstalled { return .select }
        return model.cloud?.availability == .needsKey ? .explainKey : .ignore
    }

    @MainActor
    static func signIn(
        mode: AuthMode, then model: ModelDescriptor, account: any AccountService, models: ModelStore,
        requirement: ModelRequirement = .chat
    ) async throws -> CloudSignInOutcome {
        try await account.signIn(mode: mode)
        guard account.state.isSignedIn else { return .stillSignedOut }
        await models.refresh()
        if let fresh = models.listed(for: requirement).first(where: { $0.id == model.id && $0.isInstalled }) { return .selected(fresh) }
        return .signedInOnly
    }
}

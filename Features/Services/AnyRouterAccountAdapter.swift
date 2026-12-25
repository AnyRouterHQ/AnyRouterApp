import Foundation
import Observation

@MainActor @Observable
final class AnyRouterAccountAdapter: AccountService {
    private let auth: AnyRouterAuth
    private let loader: AccountSummaryLoader
    private let telemetry: any Telemetry
    private let previews: ArtifactPreviewCache
    /// Where the last summary waits for the next launch. Never the token.
    @ObservationIgnored private let cache: UserDefaults?
    private(set) var summary: AccountSummary?
    /// A sign-in on top of another one ended in a different account, or in one that cannot be told apart from it.
    @ObservationIgnored var onAccountChange: (@MainActor () -> Void)?

    static let summaryCacheKey = "account.summaryCache"

    struct SignInFailed: LocalizedError {
        let message: String
        var isBusy = false
        var errorDescription: String? { message }
    }

    init(auth: AnyRouterAuth, loader: AccountSummaryLoader = AccountSummaryLoader(),
         telemetry: any Telemetry = NoopTelemetry(), cache: UserDefaults? = nil,
         previews: ArtifactPreviewCache = .shared) {
        self.auth = auth
        self.loader = loader
        self.telemetry = telemetry
        self.cache = cache
        self.previews = previews
        if auth.isSignedIn, let data = cache?.data(forKey: Self.summaryCacheKey) {
            summary = try? JSONDecoder().decode(AccountSummary.self, from: data)
        }
    }

    var state: AccountState {
        switch auth.state {
        case .signedOut: .signedOut
        case .signingIn: .signingIn
        case .signedIn: .signedIn
        }
    }

    func signIn(mode: AuthMode) async throws {
        await auth.signIn(mode: mode)
        try throwFailure()
        // No error and no key: the user closed the sign-in sheet.
        if case .signedIn = auth.state { telemetry.track(.signInOK) } else { telemetry.track(.signInFail(reason: "cancelled")) }
    }

    func signInAgain() async throws {
        let isNew = await auth.signInAgain()
        try throwFailure()
        guard isNew else { return telemetry.track(.signInFail(reason: "cancelled")) }
        telemetry.track(.signInOK)
        // It may be another account.
        let before = summary?.email
        forgetSignedInData()
        await refreshSummary()
        if before == nil || summary?.email != before { onAccountChange?() }
    }

    private func throwFailure() throws {
        guard let failure = auth.failure else { return }
        telemetry.track(.signInFail(reason: failure.isBusy ? "busy" : "error"))
        throw SignInFailed(message: failure.message, isBusy: failure.isBusy)
    }

    func signOut() async {
        await auth.signOut()
        forgetSignedInData()
    }

    /// Every sign-out ends here, a refused key included, so a private artifact's saved page goes with the summary.
    func forgetSignedInData() {
        summary = nil
        cache?.removeObject(forKey: Self.summaryCacheKey)
        previews.removeAll()
    }

    func refreshSummary() async {
        let store = auth.store
        // Off the main thread: a Keychain read can block for seconds on a cold boot.
        let stored = await Task.detached(priority: .userInitiated) { store.token() }.value
        guard let token = stored else {
            forgetSignedInData()
            return
        }
        guard let loaded = await loader.load(token: token) else { return }
        summary = loaded
        cache?.set(try? JSONEncoder().encode(loaded), forKey: Self.summaryCacheKey)
    }
}

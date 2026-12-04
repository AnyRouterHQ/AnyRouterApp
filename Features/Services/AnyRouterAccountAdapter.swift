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
        if let failure = auth.failure {
            telemetry.track(.signInFail(reason: failure.isBusy ? "busy" : "error"))
            throw SignInFailed(message: failure.message, isBusy: failure.isBusy)
        }
        // No error and no key: the user closed the sign-in sheet.
        if case .signedIn = auth.state { telemetry.track(.signInOK) } else { telemetry.track(.signInFail(reason: "cancelled")) }
    }

    func signOut() async {
        await auth.signOut()
        forgetSummary()
        previews.removeAll()
    }

    func forgetSummary() {
        summary = nil
        cache?.removeObject(forKey: Self.summaryCacheKey)
    }

    func refreshSummary() async {
        let store = auth.store
        // Off the main thread: a Keychain read can block for seconds on a cold boot.
        let stored = await Task.detached(priority: .userInitiated) { store.token() }.value
        guard let token = stored else {
            forgetSummary()
            return
        }
        guard let loaded = await loader.load(token: token) else { return }
        summary = loaded
        cache?.set(try? JSONEncoder().encode(loaded), forKey: Self.summaryCacheKey)
    }
}

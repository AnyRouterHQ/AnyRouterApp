import Foundation
import Observation

/// The sign-in step: Clerk's sheet and a minted key (`ClerkSigner`), or the browser flow (`OAuthClient`). Tests script it.
@MainActor
protocol OAuthSigning {
    func signIn(mode: AuthMode) async throws -> IssuedToken
    /// A new key without any UI, from a session that can still mint one. Nil when only the person can sign in again.
    func renew() async throws -> IssuedToken?
    /// A sign-in for someone who has a key already, because the session behind it is gone or refused. `save` keeps the new key
    /// and answers whether that worked. The old key is given up only after it. No call means that the user signed out meanwhile.
    func signInAgain(save: @MainActor (IssuedToken) -> Bool) async throws
    /// Revokes the stored key and ends the session behind it. Signing out always finishes on the device.
    func signOut() async
}

extension OAuthSigning {
    /// The browser flow keeps no session to mint from.
    func renew() async throws -> IssuedToken? { nil }
    func signInAgain(save: @MainActor (IssuedToken) -> Bool) async throws {
        let issued = try await signIn(mode: .signIn)
        guard save(issued) else { throw ClerkSignInFailure.message(AnyRouterAuth.keychainRefusedText) }
    }
    func signOut() async {}
}

@MainActor
@Observable
final class AnyRouterAuth {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(expiresAt: Date?)
    }

    /// Why the last sign-in or key renewal did not finish.
    struct Failure: Equatable {
        var message: String
        /// The server answered 5xx, so trying again is reasonable.
        var isBusy = false
    }

    static let keychainRefusedText = "Could not save the sign-in to the Keychain."

    private(set) var state: State = .signedOut
    private(set) var failure: Failure?

    /// How the first state is found. A Keychain read can block for seconds on a cold boot, so launch uses `deferred`.
    enum Restore {
        case immediate
        /// Show the last known state from `hints` at once, then confirm with the Keychain off the main thread.
        case deferred
    }

    static let signedInHintKey = "auth.signedInHint"
    static let expiryHintKey = "auth.expiresAtHint"

    let store: any AuthTokenStore
    private let client: any OAuthSigning
    /// Where the last known state is kept for the next launch. Not a secret: a flag and an expiry time.
    @ObservationIgnored private let hints: UserDefaults?
    /// Bumps on every applied state, so a Keychain answer that arrives late can tell it is stale.
    @ObservationIgnored private var stateVersion = 0
    @ObservationIgnored var onSignedInChange: (@MainActor (Bool) -> Void)?
    /// The silent key mint in flight, so requests that see a 401 together share one new key.
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored private var isSigningInAgain = false

    init(
        store: any AuthTokenStore = KeychainStore(), client: (any OAuthSigning)? = nil,
        restore: Restore = .immediate, hints: UserDefaults? = nil
    ) {
        self.store = store
        self.client = client ?? OAuthClient()
        self.hints = hints
        switch restore {
        case .immediate:
            refresh()
        case .deferred:
            applyHint()
            let version = stateVersion
            Task { await confirmStoredSignIn(since: version) }
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = state { return true }
        return false
    }

    func refresh() {
        let signedIn = store.token() != nil
        apply(signedIn: signedIn, expiresAt: signedIn ? store.expiresAt() : nil)
    }

    private func apply(signedIn: Bool, expiresAt: Date?) {
        let was = isSignedIn
        state = signedIn ? .signedIn(expiresAt: expiresAt) : .signedOut
        stateVersion += 1
        remember(expiresAt: expiresAt)
        if was != isSignedIn { onSignedInChange?(isSignedIn) }
    }

    private func remember(expiresAt: Date?) {
        guard let hints else { return }
        hints.set(isSignedIn, forKey: Self.signedInHintKey)
        hints.set(isSignedIn ? expiresAt?.timeIntervalSince1970 : nil, forKey: Self.expiryHintKey)
    }

    /// The state the last run ended in. A key past its remembered expiry counts as signed out.
    private func applyHint() {
        guard let hints, hints.bool(forKey: Self.signedInHintKey) else { return }
        let expiry = (hints.object(forKey: Self.expiryHintKey) as? Double).map { Date(timeIntervalSince1970: $0) }
        if let expiry, expiry <= Date() { return }
        state = .signedIn(expiresAt: expiry)
    }

    /// The Keychain read behind a deferred restore, off the main thread. A newer state (sign-in started or finished,
    /// a 401) wins over this answer.
    private func confirmStoredSignIn(since version: Int) async {
        let store = store
        let signpost = Perf.signposter.beginInterval("launch.keychain")
        let found = await Task.detached(priority: .userInitiated) { () -> (signedIn: Bool, expiresAt: Date?, expired: Bool) in
            let signedIn = store.token() != nil
            let expiry = store.expiresAt()
            return (signedIn, signedIn ? expiry : nil, !signedIn && expiry != nil)
        }.value
        Perf.signposter.endInterval("launch.keychain", signpost)
        guard version == stateVersion, state != .signingIn else { return }
        apply(signedIn: found.signedIn, expiresAt: found.expiresAt)
        // One key per device: a valid key is kept, an expired one is replaced from the session without asking.
        if found.expired { await renewKey() }
    }

    func signIn(mode: AuthMode = .signIn) async {
        guard state != .signingIn else { return }
        state = .signingIn
        failure = nil
        do {
            let issued = try await client.signIn(mode: mode)
            if !store.save(token: issued.accessToken, expiresAt: issued.expiresAt) {
                failure = Failure(message: Self.keychainRefusedText)
            }
        } catch {
            failure = Self.failure(for: error)
        }
        refresh()
    }

    /// Signs in once more while the key stays: a key can still answer when the session behind it is gone, and then what needs
    /// the session (the sync of bots) fails. Nothing changes until it worked, so closing the sheet or an error leaves the
    /// account, its bots and its replies alone. True when there is a new sign-in.
    func signInAgain() async -> Bool {
        guard !isSigningInAgain else { return false }
        isSigningInAgain = true
        defer { isSigningInAgain = false }
        failure = nil
        do {
            try await client.signInAgain { replaceKey(with: $0) }
            return true
        } catch {
            failure = Self.failure(for: error)
            return false
        }
    }

    /// The key and the state change together, so a sign-out right after it finds the new key.
    private func replaceKey(with issued: IssuedToken) -> Bool {
        let old = store.token(), oldExpiry = store.expiresAt()
        guard store.save(token: issued.accessToken, expiresAt: issued.expiresAt) else {
            // A write that the Keychain refuses has removed the old key already.
            if let old { store.save(token: old, expiresAt: oldExpiry) }
            refresh()
            return false
        }
        let was = isSignedIn
        apply(signedIn: true, expiresAt: issued.expiresAt)
        // It may be another account, so everyone hears of it, as after a sign-out and a sign-in.
        if was { onSignedInChange?(true) }
        return true
    }

    /// Nil when the user closed the sheet.
    private static func failure(for error: any Error) -> Failure? {
        switch error {
        case ClerkSignInFailure.cancelled, OAuthClient.Failure.cancelled: nil
        case ClerkSignInFailure.busy, OAuthClient.Failure.busy: Failure(message: error.localizedDescription, isBusy: true)
        default: Failure(message: error.localizedDescription)
        }
    }

    /// Revokes the key and ends the session first, so the key's hash and the session token are still there to do it.
    func signOut() async {
        await client.signOut()
        store.clear()
        failure = nil
        refresh()
    }

    /// Engine saw a 401: the key expired or was revoked. A live session mints the next key without UI; only without
    /// one does the person end up signed out. A 401 that arrives while a new key is being minted waits for that key.
    func handleUnauthorized() async {
        if renewal == nil { store.clear() }
        await renewKey()
    }

    private func renewKey() async {
        if let renewal { return await renewal.value }
        let task = Task {
            if let issued = try? await client.renew(), !store.save(token: issued.accessToken, expiresAt: issued.expiresAt) {
                failure = Failure(message: Self.keychainRefusedText)
            }
            refresh()
        }
        renewal = task
        await task.value
        renewal = nil
    }

    func makeEngine(
        config: AnyRouterConfig = .standard, session: URLSession = .shared, catalog: ModelCatalogCache = ModelCatalogCache()
    ) -> AnyRouterEngine {
        AnyRouterEngine(tokens: store, config: config, session: session, catalog: catalog) { [weak self] in
            await self?.handleUnauthorized()
        }
    }
}

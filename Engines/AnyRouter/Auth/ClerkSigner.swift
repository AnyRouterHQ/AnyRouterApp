import Foundation
import OSLog

/// What `ClerkSigner` needs from Clerk. `ClerkSessionAdapter` is the live one; tests script it.
@MainActor
protocol ClerkSessioning: AnyObject {
    func hasSession() async -> Bool
    func presentSignIn(mode: AuthMode) async -> Bool
    /// A fresh session token: the Bearer for the key endpoints.
    func sessionToken() async throws -> String
    func signOut() async
}

protocol KeyMinting: Sendable {
    func mint(bearer: String) async throws -> MintedKey
    func revoke(hash: String, bearer: String) async throws
}

struct MintedKey: Sendable, Equatable {
    var key: String
    /// The id that revokes the key. The server returns the raw key only once; the hash is how the app names it later.
    var hash: String
    var expiresAt: Date?
}

enum ClerkSignInFailure: LocalizedError, Equatable {
    case cancelled
    /// The server answered 5xx. Shown as a neutral "try again", not as the raw server text.
    case busy
    /// The server will not create a key for this account (a Free-plan limit, a blocked account). Its text says why;
    /// asking again gives the same answer.
    case refused(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: "Sign-in was cancelled."
        case .busy: "AnyRouter is busy. Try again."
        case .refused(let text), .message(let text): text
        }
    }
}

@MainActor
final class ClerkSigner: OAuthSigning {
    private let clerk: any ClerkSessioning
    private let keys: any KeyMinting
    private let store: any AuthTokenStore
    /// Tells a key that arrives late that the user has signed out since it was asked for.
    private var signOuts = 0
    private let log = Logger(subsystem: "oneni.anyr.app", category: "auth")

    init(clerk: any ClerkSessioning, keys: any KeyMinting, store: any AuthTokenStore) {
        self.clerk = clerk
        self.keys = keys
        self.store = store
    }

    func signIn(mode: AuthMode) async throws -> IssuedToken {
        let hasSession = await clerk.hasSession()
        if !hasSession {
            let signedIn = await clerk.presentSignIn(mode: mode)
            guard signedIn else { throw ClerkSignInFailure.cancelled }
        }
        return try await mintKey()
    }

    /// A session that is still here is one the server refused: it would skip the sheet and be refused again.
    func signInAgain(save: @MainActor (IssuedToken) -> Bool) async throws {
        if await clerk.hasSession() { await clerk.signOut() }
        guard await clerk.presentSignIn(mode: .signIn) else { throw ClerkSignInFailure.cancelled }
        let signOutsBefore = signOuts
        let bearer: String, minted: MintedKey
        do {
            bearer = try await clerk.sessionToken()
            minted = try await keys.mint(bearer: bearer)
        } catch {
            // The old key stays, so a session that may be of another account must not stay beside it: bots would sync to it.
            // After a sign-out it is gone already, and a session that is here now is of a newer sign-in.
            if signOuts == signOutsBefore { await clerk.signOut() }
            throw error
        }
        guard signOuts == signOutsBefore else {
            // The user signed out while the key was on its way, so it must not sign them in again.
            try? await keys.revoke(hash: minted.hash, bearer: bearer)
            throw ClerkSignInFailure.cancelled
        }
        let old = store.keyHash()
        guard save(IssuedToken(accessToken: minted.key, expiresAt: minted.expiresAt)) else {
            await clerk.signOut()
            try? await keys.revoke(hash: minted.hash, bearer: bearer)
            throw ClerkSignInFailure.message(AnyRouterAuth.keychainRefusedText)
        }
        store.saveKeyHash(minted.hash)
        // Not to leave a key behind: an account may hold only a few. One of another account is refused, and expires.
        if let old { try? await keys.revoke(hash: old, bearer: bearer) }
    }

    func renew() async throws -> IssuedToken? {
        guard await clerk.hasSession() else { return nil }
        return try await mintKey()
    }

    /// The Clerk session token. Account deletion and reply reports take only this, never the device key.
    func sessionToken() async throws -> String {
        // `hasSession` loads Clerk's saved client first; right after launch no session yet is not signed out yet.
        guard await clerk.hasSession() else {
            throw ClerkSignInFailure.message("The sign-in session has ended. Sign in again.")
        }
        return try await clerk.sessionToken()
    }

    func signOut() async {
        signOuts += 1
        // A key from the browser sign-in has no hash, and without a session there is no Bearer to revoke with.
        if let hash = store.keyHash(), await clerk.hasSession() {
            do {
                let bearer = try await clerk.sessionToken()
                try await keys.revoke(hash: hash, bearer: bearer)
            } catch {
                // The key stays valid on the server until it expires; the device forgets it either way.
                log.error("Could not revoke the key on sign-out: \(error.localizedDescription, privacy: .public)")
            }
        }
        store.saveKeyHash(nil)
        await clerk.signOut()
    }

    private func mintKey() async throws -> IssuedToken {
        let signOutsBefore = signOuts
        let bearer = try await clerk.sessionToken()
        let minted = try await keys.mint(bearer: bearer)
        guard signOuts == signOutsBefore else {
            // The user signed out while the key was on its way, so it must not sign them in again.
            try? await keys.revoke(hash: minted.hash, bearer: bearer)
            throw ClerkSignInFailure.cancelled
        }
        store.saveKeyHash(minted.hash)
        return IssuedToken(accessToken: minted.key, expiresAt: minted.expiresAt)
    }
}

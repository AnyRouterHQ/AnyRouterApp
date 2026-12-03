import Foundation
import OSLog

/// What `ClerkSigner` needs from Clerk. `ClerkSessionAdapter` is the live one; tests script it.
@MainActor
protocol ClerkSessioning: AnyObject {
    /// Whether an active session exists, once Clerk has loaded the one it keeps on the device.
    func hasSession() async -> Bool
    /// Shows Clerk's sign-in sheet. True when it closed with an active session.
    func presentSignIn(mode: AuthMode) async -> Bool
    /// A fresh session token: the Bearer for the key endpoints.
    func sessionToken() async throws -> String
    func signOut() async
}

/// Mints and revokes this device's `sk-ar-` key with a Clerk session token. `KeyMintClient` is the real one.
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

/// Sign-in through Clerk: a session from Clerk's sheet (or the one already on the device), then an `sk-ar-` key
/// minted with the session token. Inference only ever uses the key; the session stays with Clerk.
@MainActor
final class ClerkSigner: OAuthSigning {
    private let clerk: any ClerkSessioning
    private let keys: any KeyMinting
    private let store: any AuthTokenStore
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

    func renew() async throws -> IssuedToken? {
        guard await clerk.hasSession() else { return nil }
        return try await mintKey()
    }

    func signOut() async {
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
        let bearer = try await clerk.sessionToken()
        let minted = try await keys.mint(bearer: bearer)
        store.saveKeyHash(minted.hash)
        return IssuedToken(accessToken: minted.key, expiresAt: minted.expiresAt)
    }
}

import Foundation
import Testing
@testable import AnyRouter

@MainActor
private final class FakeClerk: ClerkSessioning {
    var session: Bool
    var sheetSignsIn: Bool
    var sheets: [AuthMode] = []
    var signOuts = 0

    init(session: Bool = false, sheetSignsIn: Bool = true) {
        self.session = session
        self.sheetSignsIn = sheetSignsIn
    }

    func hasSession() async -> Bool { session }

    func presentSignIn(mode: AuthMode) async -> Bool {
        sheets.append(mode)
        session = sheetSignsIn
        return sheetSignsIn
    }

    func sessionToken() async throws -> String { "clerk-jwt" }

    func signOut() async {
        signOuts += 1
        session = false
    }
}

private final class FakeKeys: KeyMinting, @unchecked Sendable {
    private let lock = NSLock()
    private var failure: ClerkSignInFailure?
    private let revokeFails: Bool
    private var minted = 0
    private var revokedHashes: [String] = []
    private var seenBearers: [String] = []
    private var duringMint: (@Sendable () async -> Void)?

    init(failure: ClerkSignInFailure? = nil, revokeFails: Bool = false) {
        self.failure = failure
        self.revokeFails = revokeFails
    }

    /// Runs once, while the next key is on its way.
    func duringNextMint(_ work: @escaping @Sendable () async -> Void) { lock.withLock { duringMint = work } }

    var mints: Int { lock.withLock { minted } }
    var revoked: [String] { lock.withLock { revokedHashes } }
    var bearers: [String] { lock.withLock { seenBearers } }

    func mint(bearer: String) async throws -> MintedKey {
        let (n, failure, work) = lock.withLock { () -> (Int, ClerkSignInFailure?, (@Sendable () async -> Void)?) in
            minted += 1
            seenBearers.append(bearer)
            defer { duringMint = nil }
            return (minted, self.failure, duringMint)
        }
        await work?()
        try await Task.sleep(for: .milliseconds(30))
        if let failure { throw failure }
        return MintedKey(key: "sk-ar-v1-\(n)", hash: "hash-\(n)", expiresAt: Date(timeIntervalSinceNow: 3600))
    }

    func revoke(hash: String, bearer: String) async throws {
        lock.withLock {
            revokedHashes.append(hash)
            seenBearers.append(bearer)
        }
        if revokeFails { throw ClerkSignInFailure.busy }
    }
}

/// Refuses one value. Like the Keychain, it has removed the old value by then.
private struct RefusingBacking: SecretBacking {
    let base = InMemoryBacking()
    let refused: String

    func read(_ account: String) -> String? { base.read(account) }
    func write(_ account: String, _ value: String?) -> Bool {
        _ = base.write(account, value == refused ? nil : value)
        return value != refused
    }
}

@MainActor
struct ClerkSignerTests {
    private let store = KeychainStore(backing: InMemoryBacking())

    private func makeAuth(_ clerk: FakeClerk, _ keys: FakeKeys, restore: AnyRouterAuth.Restore = .immediate) -> AnyRouterAuth {
        AnyRouterAuth(store: store, client: ClerkSigner(clerk: clerk, keys: keys, store: store), restore: restore)
    }

    @Test func signedOutGoesThroughTheSheetToASessionAndAKey() async {
        let clerk = FakeClerk()
        let keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        #expect(auth.isSignedIn)
        #expect(clerk.sheets == [.signIn])
        // The key, never the session token, is what inference uses; the token is only the Bearer for the mint.
        #expect(store.token() == "sk-ar-v1-1")
        #expect(store.keyHash() == "hash-1")
        #expect(store.expiresAt() != nil)
        #expect(keys.bearers == ["clerk-jwt"])
    }

    @Test func aSessionAlreadyOnTheDeviceSkipsTheSheet() async {
        let clerk = FakeClerk(session: true)
        let auth = makeAuth(clerk, FakeKeys())
        await auth.signIn()
        #expect(auth.isSignedIn)
        #expect(clerk.sheets.isEmpty)
    }

    @Test func createAccountOpensTheSheetForSignUp() async {
        let clerk = FakeClerk()
        await makeAuth(clerk, FakeKeys()).signIn(mode: .signUp)
        #expect(clerk.sheets == [.signUp])
    }

    @Test func closingTheSheetWithoutASessionIsACancelNotAnError() async {
        let keys = FakeKeys()
        let auth = makeAuth(FakeClerk(sheetSignsIn: false), keys)
        await auth.signIn()
        #expect(auth.state == .signedOut)
        #expect(auth.failure == nil)
        #expect(keys.mints == 0)
    }

    @Test func aRefusedMintShowsTheServerTextAndIsNotBusy() async {
        let text = "Free-plan accounts can hold up to 3 active API keys."
        let auth = makeAuth(FakeClerk(), FakeKeys(failure: .refused(text)))
        await auth.signIn()
        #expect(auth.state == .signedOut)
        #expect(auth.failure == AnyRouterAuth.Failure(message: text))
        #expect(store.token() == nil)
    }

    @Test func aBusyServerIsFlaggedBusy() async {
        let auth = makeAuth(FakeClerk(), FakeKeys(failure: .busy))
        await auth.signIn()
        #expect(auth.failure == AnyRouterAuth.Failure(message: "AnyRouter is busy. Try again.", isBusy: true))
    }

    @Test func signOutRevokesTheKeyThenEndsTheSession() async {
        let clerk = FakeClerk()
        let keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        await auth.signOut()
        #expect(keys.revoked == ["hash-1"])
        #expect(keys.bearers.last == "clerk-jwt")
        #expect(clerk.signOuts == 1)
        #expect(auth.state == .signedOut)
        #expect(store.token() == nil)
        #expect(store.keyHash() == nil)
    }

    @Test func signOutFinishesOnTheDeviceWhenTheRevokeFails() async {
        let clerk = FakeClerk()
        let auth = makeAuth(clerk, FakeKeys(revokeFails: true))
        await auth.signIn()
        await auth.signOut()
        #expect(auth.state == .signedOut)
        #expect(clerk.signOuts == 1)
        #expect(store.token() == nil)
    }

    @Test func aBrowserKeyWithoutASessionSignsOutWithoutARevoke() async {
        let clerk = FakeClerk()
        let keys = FakeKeys()
        store.save(token: "sk-ar-browser", expiresAt: nil)
        let auth = makeAuth(clerk, keys)
        #expect(auth.isSignedIn)
        await auth.signOut()
        #expect(keys.revoked.isEmpty)
        #expect(auth.state == .signedOut)
    }

    /// The key still answers while the session has ended or the server refuses it: bots do not sync (TestFlight #110).
    @Test(arguments: [true, false])
    func signingInAgainAsksEvenWithASessionAndTellsEveryoneOnlyWhenItWorked(hasSession: Bool) async {
        let clerk = FakeClerk()
        let keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        clerk.session = hasSession
        var changes: [Bool] = []
        auth.onSignedInChange = { changes.append($0) }

        clerk.sheetSignsIn = false
        let cancelled = await auth.signInAgain()
        #expect(!cancelled && auth.isSignedIn && auth.failure == nil && changes.isEmpty)
        #expect(store.token() == "sk-ar-v1-1", "closing the sheet leaves the key and the account")

        clerk.sheetSignsIn = true
        let worked = await auth.signInAgain()
        #expect(worked && changes == [true] && store.token() == "sk-ar-v1-2")
        #expect(clerk.sheets.count == 3 && clerk.signOuts == (hasSession ? 1 : 0))
        #expect(keys.revoked == ["hash-1"], "the key before it is not left behind")
    }

    @Test func aSignInAgainThatIsRefusedKeepsTheAccountAndSaysWhy() async {
        let clerk = FakeClerk()
        store.save(token: "sk-ar-old", expiresAt: nil)
        let auth = makeAuth(clerk, FakeKeys(failure: .busy))
        let worked = await auth.signInAgain()
        #expect(!worked && auth.isSignedIn && auth.failure?.isBusy == true && store.token() == "sk-ar-old")
        #expect(clerk.signOuts == 1 && !clerk.session, "the new session may be of another account, so it does not stay with the old key")
    }

    @Test func aSignOutWhileTheNewKeyIsOnItsWayWins() async {
        let clerk = FakeClerk(), keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        keys.duringNextMint { await auth.signOut() }
        let worked = await auth.signInAgain()
        #expect(!worked && auth.state == .signedOut && auth.failure == nil && store.token() == nil && store.keyHash() == nil)
        #expect(!clerk.session && keys.revoked == ["hash-1", "hash-2"], "the late key is given back")
    }

    @Test func aLateKeyLeavesANewerSignInAlone() async {
        let clerk = FakeClerk(), keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        keys.duringNextMint {
            await auth.signOut()
            await auth.signIn()
        }
        let worked = await auth.signInAgain()
        #expect(!worked && auth.isSignedIn && clerk.session && store.token() == "sk-ar-v1-3" && store.keyHash() == "hash-3")
        #expect(keys.revoked == ["hash-1", "hash-2"])
    }

    @Test func aNewKeyThatCannotBeSavedLeavesTheOldOneInUse() async {
        let store = KeychainStore(backing: RefusingBacking(refused: "sk-ar-v1-2"))
        let clerk = FakeClerk(), keys = FakeKeys()
        let auth = AnyRouterAuth(store: store, client: ClerkSigner(clerk: clerk, keys: keys, store: store))
        await auth.signIn()
        let expiry = store.expiresAt()
        let worked = await auth.signInAgain()
        #expect(!worked && auth.isSignedIn && auth.failure?.message == AnyRouterAuth.keychainRefusedText)
        #expect(store.token() == "sk-ar-v1-1" && store.keyHash() == "hash-1" && store.expiresAt() == expiry)
        #expect(keys.revoked == ["hash-2"] && !clerk.session, "only the key that nobody uses is revoked")
    }

    @Test func aSignOutDuringASilentRenewalWins() async {
        let clerk = FakeClerk(), keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        keys.duringNextMint { await auth.signOut() }
        let api = StubbedAPI { _ in StubRegistry.Reply(status: 401, body: Data("{}".utf8)) }
        _ = try? await auth.makeEngine(config: api.config, session: api.session).availableModels()
        #expect(!auth.isSignedIn && store.token() == nil && store.keyHash() == nil)
        // The server refused the first key, so the app has forgotten it already.
        #expect(keys.mints == 2 && keys.revoked == ["hash-2"], "the late key is given back")
    }

    @Test func a401WithALiveSessionMintsANewKeyWithoutSigningOut() async {
        let keys = FakeKeys()
        let auth = makeAuth(FakeClerk(), keys)
        await auth.signIn()
        var changes: [Bool] = []
        auth.onSignedInChange = { changes.append($0) }
        let api = StubbedAPI { _ in StubRegistry.Reply(status: 401, body: Data("{}".utf8)) }
        _ = try? await auth.makeEngine(config: api.config, session: api.session).availableModels()
        #expect(auth.isSignedIn)
        #expect(store.token() == "sk-ar-v1-2")
        #expect(store.keyHash() == "hash-2")
        // No signed-out blip: the account summary, the cloud list and the MCP connection stay.
        #expect(changes.isEmpty)
    }

    @Test func two401sAtOnceShareOneNewKey() async {
        let keys = FakeKeys()
        let auth = makeAuth(FakeClerk(), keys)
        await auth.signIn()
        async let first: Void = auth.handleUnauthorized()
        async let second: Void = auth.handleUnauthorized()
        _ = await (first, second)
        #expect(keys.mints == 2)
        #expect(store.token() == "sk-ar-v1-2")
    }

    @Test func a401WithoutASessionSignsOut() async {
        let clerk = FakeClerk()
        let keys = FakeKeys()
        let auth = makeAuth(clerk, keys)
        await auth.signIn()
        clerk.session = false
        await auth.handleUnauthorized()
        #expect(auth.state == .signedOut)
        #expect(keys.mints == 1)
    }

    @Test func launchReplacesAnExpiredKeyFromTheSession() async {
        store.save(token: "sk-ar-old", expiresAt: Date(timeIntervalSinceNow: -60))
        let keys = FakeKeys()
        let auth = makeAuth(FakeClerk(session: true), keys, restore: .deferred)
        #expect(await waitUntil { auth.isSignedIn })
        #expect(keys.mints == 1)
        #expect(store.token() == "sk-ar-v1-1")
    }

    @Test func launchKeepsAValidKeyAndMintsNothing() async {
        store.save(token: "sk-ar-valid", expiresAt: Date(timeIntervalSinceNow: 3600))
        let keys = FakeKeys()
        let auth = makeAuth(FakeClerk(session: true), keys, restore: .deferred)
        #expect(await waitUntil { auth.isSignedIn })
        #expect(keys.mints == 0)
        #expect(store.token() == "sk-ar-valid")
    }

    @Test func theSessionTokenIsHandedOutWhileASessionLives() async throws {
        let signer = ClerkSigner(clerk: FakeClerk(session: true), keys: FakeKeys(), store: store)
        #expect(try await signer.sessionToken() == "clerk-jwt")
    }

    @Test func withoutASessionTheSessionTokenIsRefusedWithASignInAgainMessage() async {
        let signer = ClerkSigner(clerk: FakeClerk(session: false), keys: FakeKeys(), store: store)
        await #expect(throws: ClerkSignInFailure.message("The sign-in session has ended. Sign in again.")) {
            try await signer.sessionToken()
        }
    }

    @Test func eachFailureReadsAsOneLine() {
        #expect(ClerkSignInFailure.cancelled.localizedDescription == "Sign-in was cancelled.")
        #expect(ClerkSignInFailure.message("AnyRouter returned no key.").localizedDescription == "AnyRouter returned no key.")
    }

    @Test func storesWithoutAHashHaveNothingToRevoke() {
        let spy = SpyTokenStore(tokens: ["sk-ar-1"])
        spy.saveKeyHash("hash-1")
        #expect(spy.keyHash() == nil)
    }
}

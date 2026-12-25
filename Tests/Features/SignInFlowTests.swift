import Foundation
import Testing
@testable import AnyRouter

private final class MemoryTokenStore: AuthTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?
    func token() -> String? { lock.withLock { stored } }
    func expiresAt() -> Date? { nil }
    func save(token: String, expiresAt: Date?) -> Bool { lock.withLock { stored = token }; return true }
    func clear() { lock.withLock { stored = nil } }
}

@MainActor
private final class StubBrowser: OAuthSigning {
    var result: Result<IssuedToken, Error>
    private(set) var modes: [AuthMode] = []
    init(_ result: Result<IssuedToken, Error>) { self.result = result }
    func signIn(mode: AuthMode) async throws -> IssuedToken {
        modes.append(mode)
        return try result.get()
    }
}

@MainActor
struct AccountSignUpTests {
    private func adapter(_ browser: StubBrowser) -> AnyRouterAccountAdapter {
        AnyRouterAccountAdapter(auth: AnyRouterAuth(store: MemoryTokenStore(), client: browser))
    }

    @Test func createAccountSignsInWithTheSameKey() async throws {
        let browser = StubBrowser(.success(IssuedToken(accessToken: "sk-ar-new", expiresAt: nil)))
        let account = adapter(browser)
        try await account.signIn(mode: .signUp)
        #expect(browser.modes == [.signUp])
        #expect(account.state.isSignedIn)
    }

    @Test func theDefaultSignInUsesTheSignInPage() async throws {
        let browser = StubBrowser(.success(IssuedToken(accessToken: "sk-ar-new", expiresAt: nil)))
        try await adapter(browser).signIn()
        #expect(browser.modes == [.signIn])
    }

    @Test func closingTheSheetReturnsWithoutAnErrorAndStaysSignedOut() async throws {
        let account = adapter(StubBrowser(.failure(OAuthClient.Failure.cancelled)))
        try await account.signIn(mode: .signUp)
        #expect(!account.state.isSignedIn)
    }

    @Test func signingInAgainSaysWhatWentWrongAndNothingOnACancel() async throws {
        let browser = StubBrowser(.success(IssuedToken(accessToken: "sk-ar-1", expiresAt: nil)))
        let account = AnyRouterAccountAdapter(
            auth: AnyRouterAuth(store: MemoryTokenStore(), client: browser),
            loader: AccountSummaryLoader(fetch: { _ in (Data(#"{"name":"Ada"}"#.utf8), 200) }))
        try await account.signIn()
        try await account.signInAgain()
        #expect(account.summary?.displayName == "Ada", "it may be another account, so its summary is read again")
        #expect(browser.modes == [.signIn, .signIn] && account.state.isSignedIn)
        browser.result = .failure(OAuthClient.Failure.cancelled)
        try await account.signInAgain()
        browser.result = .failure(OAuthClient.Failure.busy)
        await #expect(throws: AnyRouterAccountAdapter.SignInFailed.self) { try await account.signInAgain() }
        #expect(account.state.isSignedIn, "the account stays")
    }

    @Test func aBusyServerThrowsAnErrorTheScreenCanRetry() async {
        let account = adapter(StubBrowser(.failure(OAuthClient.Failure.busy)))
        do {
            try await account.signIn(mode: .signUp)
            Issue.record("expected a failure")
        } catch let error as AnyRouterAccountAdapter.SignInFailed {
            #expect(error.isBusy)
        } catch {
            Issue.record("wrong error \(error)")
        }
    }

    @Test func anyOtherFailureIsNotBusy() async {
        let account = adapter(StubBrowser(.failure(OAuthClient.Failure.message("nope"))))
        do {
            try await account.signIn()
            Issue.record("expected a failure")
        } catch let error as AnyRouterAccountAdapter.SignInFailed {
            #expect(!error.isBusy)
            #expect(error.message == "nope")
        } catch {
            Issue.record("wrong error \(error)")
        }
    }
}

import Foundation
import Observation

enum AccountState: Equatable, Sendable {
    case signedOut
    case signingIn
    case signedIn(label: String?)
}

@MainActor
protocol AccountService: AnyObject {
    var state: AccountState { get }
    var summary: AccountSummary? { get }
    /// Opens the browser sign-in (`.signIn`) or sign-up (`.signUp`). Both end signed in. Returns on cancel without an error.
    func signIn(mode: AuthMode) async throws
    func signOut() async
    func refreshSummary() async
}

extension AccountService {
    func signIn() async throws { try await signIn(mode: .signIn) }
}

extension AccountState {
    var isSignedIn: Bool {
        if case .signedIn = self { return true }
        return false
    }
}

@MainActor @Observable
final class UnavailableAccountService: AccountService {
    private(set) var state: AccountState = .signedOut

    struct Unavailable: LocalizedError {
        var errorDescription: String? { "Sign-in is not available in this build." }
    }

    func signIn(mode: AuthMode) async throws { throw Unavailable() }
    func signOut() async {}
    var summary: AccountSummary? { nil }
    func refreshSummary() async {}
}

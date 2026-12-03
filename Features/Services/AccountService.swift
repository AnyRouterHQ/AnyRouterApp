import Foundation

enum AccountState: Equatable, Sendable {
    case signedOut
    case signingIn
    case signedIn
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

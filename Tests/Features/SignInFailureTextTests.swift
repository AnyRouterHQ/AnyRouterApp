import Testing

@testable import AnyRouter

struct SignInFailureTextTests {
    @Test func aServerRefusalBecomesOneGenericLine() {
        #expect(SignInFailureText.plain(for: "invalid_request: redirect_uri is not registered") == SignInFailureText.generic)
        #expect(SignInFailureText.plain(for: "Registration failed (HTTP 400)") == SignInFailureText.generic)
    }

    @Test func aDeclinedSignInSaysSo() {
        #expect(SignInFailureText.plain(for: "access_denied: The user denied access") == SignInFailureText.declined)
    }

    @Test func noNetworkSaysToCheckTheConnection() {
        #expect(SignInFailureText.plain(for: "The Internet connection appears to be offline.") == SignInFailureText.offline)
        #expect(SignInFailureText.plain(for: "The request timed out.") == SignInFailureText.offline)
    }

    /// The Free-plan gate and a blocked account explain themselves and do not change on a retry: shown as written.
    @Test func aKeyRefusalIsShownAsWrittenAndIsNotRetried() {
        let cap = "Free-plan accounts can hold up to 3 active API keys. Delete a key you no longer use, upgrade to Go, or buy credits to create more."
        let banned = "This account is blocked and cannot create API keys. Contact support if this is a mistake."
        #expect(SignInFailureText.plain(for: cap) == cap)
        #expect(SignInFailureText.plain(for: banned) == banned)
        #expect(SignInFailureText.isRefusal(cap))
        #expect(!SignInFailureText.isRefusal("Clerk token verification failed"))
        #expect(!SignInFailureText.isRefusal(SignInFailureText.busy))
    }

    @Test func theBusyLineStaysAsIs() {
        #expect(SignInFailureText.plain(for: SignInFailureText.busy) == SignInFailureText.busy)
    }
}

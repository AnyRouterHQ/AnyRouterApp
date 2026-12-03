import ClerkKit
import ClerkKitUI
import OSLog
import SwiftUI
import UIKit

/// The live Clerk session behind `ClerkSigner`. It needs a configured Clerk and a window, so unit tests script
/// `ClerkSessioning` instead.
@MainActor
final class ClerkSessionAdapter: ClerkSessioning {
    private let log = Logger(subsystem: "oneni.anyr.app", category: "auth")

    func hasSession() async -> Bool {
        let clerk = Clerk.shared
        // At launch Clerk may still be loading the client it keeps on the device: no session yet is not signed out yet.
        if !clerk.isLoaded { _ = try? await clerk.refreshClient() }
        return clerk.session?.status == .active
    }

    func sessionToken() async throws -> String {
        guard let token = try await Clerk.shared.auth.getToken() else {
            throw ClerkSignInFailure.message("The sign-in session has ended. Sign in again.")
        }
        return token
    }

    func signOut() async {
        do {
            try await Clerk.shared.auth.signOut()
        } catch {
            log.error("Clerk sign-out failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Presented from UIKit on the topmost view controller: sign-in starts from screens that are sheets themselves (the
    /// model picker, Settings), and a SwiftUI `.sheet` on one root view cannot show over them.
    func presentSignIn(mode: AuthMode) async -> Bool {
        guard let presenter = Self.topViewController() else { return false }
        return await withCheckedContinuation { continuation in
            let sheet = ClerkSheetHost(rootView: ClerkSignInSheet(mode: mode == .signUp ? .signUp : .signInOrUp))
            // AuthView closes itself on success and on its close button; a swipe closes it too. Each ends here once.
            sheet.onDismissed = { continuation.resume(returning: Clerk.shared.session?.status == .active) }
            presenter.present(sheet, animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

private struct ClerkSignInSheet: View {
    let mode: AuthView.Mode

    var body: some View {
        AuthView(mode: mode).environment(Clerk.shared)
    }
}

private final class ClerkSheetHost: UIHostingController<ClerkSignInSheet> {
    var onDismissed: (@MainActor () -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed, let onDismissed else { return }
        self.onDismissed = nil
        onDismissed()
    }
}

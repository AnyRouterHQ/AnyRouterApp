import ClerkKit
import Foundation

/// Starts Clerk once at launch with the key from Info.plist (`ClerkPublishableKey`, from `CLERK_PUBLISHABLE_KEY`).
@MainActor
enum ClerkSetup {
    static func configure(bundle: Bundle = .main) {
        let key = bundle.object(forInfoDictionaryKey: "ClerkPublishableKey") as? String ?? ""
        // An unset or development key leaves sign-in broken against production anyrouter.dev, so a debug build stops here.
        assert(key.hasPrefix("pk_live_"), "CLERK_PUBLISHABLE_KEY must be the production pk_live_ key")
        // No Clerk telemetry, and no Clerk-drawn update screen over the app.
        Clerk.configure(publishableKey: key, options: .init(telemetryEnabled: false, updateRequiredViewEnabled: false))
    }
}

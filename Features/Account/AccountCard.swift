import SwiftUI

/// Account rows at the top of Settings: the row that opens the account page, or the sign-in prompt.
/// Standard list rows; the caller puts them in a `Section`.
struct AccountCard: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(\.scenePhase) private var scenePhase
    @State private var signInError: String?

    /// Where the verification link is sent and resent from. The API has no resend call.
    private static let emailSettingsURL = URL(string: "https://anyrouter.dev/dashboard/settings")!

    var body: some View {
        Group {
            switch app.account.state {
            case .signedOut: signedOut
            case .signingIn:
                HStack(spacing: 12) { ProgressView(); Text("Signing in…").foregroundStyle(.secondary) }
            case .signedIn: signedIn
            }
        }
        .task(id: app.account.state) { await app.account.refreshSummary() }
        // Coming back from the browser after verifying: clear the note without a restart.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await app.account.refreshSummary() } }
        }
    }

    @ViewBuilder
    private var signedOut: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("AnyRouter").font(.headline)
                Text("Sign in to use cloud models.").font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            ARLogoMark(size: 32).foregroundStyle(.primary)
        }
        // Buttons that look like buttons: with a mono tint, plain list buttons read as static text.
        Button { signIn(.signIn) } label: {
            Text("Sign in with AnyRouter").frame(maxWidth: .infinity).prominentLabel()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .listRowSeparator(.visible, edges: .top)
        Button { signIn(.signUp) } label: {
            Text("Create account").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .listRowSeparator(.visible, edges: .top)
        if let signInError {
            SignInFailureNotice(raw: signInError, tint: .secondary)
            if !SignInFailureText.isRefusal(signInError) { Button("Try again") { signIn(.signIn) } }
        }
    }

    @ViewBuilder
    private var signedIn: some View {
        let summary = app.account.summary
        NavigationLink(value: SettingsDestination.account) {
            AccountHeader(summary: summary, subtitle: summary?.subtitle)
        }
        .accessibilityIdentifier("account.row")
        if summary?.needsEmailVerification == true {
            VStack(alignment: .leading, spacing: 4) {
                Label("Verify your email", systemImage: "envelope.badge")
                Text("Chat works as usual. Some free credits wait until your email is verified.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Link(destination: Self.emailSettingsURL) {
                ListRow("Verify on anyrouter.dev", icon: { Image(systemName: "envelope") }) { OutboundArrow() }
            }
            .foregroundStyle(.primary)
            .accessibilityHint("Opens in Safari")
        }
    }

    private func signIn(_ mode: AuthMode) {
        signInError = nil
        Task {
            do {
                try await app.account.signIn(mode: mode)
                signInError = nil
                await models.refresh()
            } catch {
                signInError = error.localizedDescription
            }
        }
    }
}

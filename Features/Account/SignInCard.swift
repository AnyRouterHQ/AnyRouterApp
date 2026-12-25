import SwiftUI

/// The one look of "sign in to AnyRouter": Settings, AnyRouter Models and the page of a cloud model in the picker. The
/// caller signs in and keeps the error, so the card stays as it is while the sign-in sheet is up.
struct SignInCard: View {
    var title: LocalizedStringKey = "Sign in to AnyRouter"
    /// Only what is saved to the account today. Chats stay on the device.
    var message: LocalizedStringKey = "Use cloud models, and keep your bots on all your devices."
    let error: String?
    let isWorking: Bool
    let signIn: (AuthMode) -> Void

    var body: some View {
        VStack(spacing: 16) {
            ARLogoMark(size: 48).foregroundStyle(.primary).accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(title).font(.title3.bold())
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if let error { SignInFailureNotice(raw: error) }
            VStack(spacing: 4) {
                Button { signIn(.signIn) } label: {
                    Group {
                        if isWorking { ProgressView() } else { Text("Sign in") }
                    }
                    .frame(maxWidth: .infinity)
                    .prominentLabel()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityLabel("Sign in with AnyRouter")
                .accessibilityIdentifier("signin.sign-in")
                // A style of its own on both buttons: in a list row, plain ones would share one tap.
                Button { signIn(.signUp) } label: {
                    Text("Create account").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("signin.create-account")
            }
            .disabled(isWorking)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

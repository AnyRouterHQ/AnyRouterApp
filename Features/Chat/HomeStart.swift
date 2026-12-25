import SwiftUI

/// What an empty chat offers when no model can answer yet: sign in, or one model for this device. A first launch on a
/// device with Apple Intelligence never shows it.
struct HomeStart: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    let onError: (String) -> Void
    @State private var isSigningIn = false

    private var hub: any ModelHubService { app.hub }

    /// None while a model is on its way: the download bar at the top of the chat shows that one.
    private var recommended: LocalModelEntry? {
        guard !hub.catalog.contains(where: { hub.downloadState(for: $0.id).isActive }) else { return nil }
        return OnboardingLogic.recommendedLocal(in: hub.catalog)
    }

    var body: some View {
        VStack(spacing: 8) {
            if app.account.state.isSignedIn {
                primary("Choose Model", id: "home.start.model") { shell.isModelPickerPresented = true }
            } else {
                primary("Sign in with AnyRouter", id: "home.start.sign-in", action: signIn).disabled(isSigningIn)
            }
            if let recommended {
                Button { hub.download(recommended) } label: {
                    Text(HomeLogic.downloadTitle(recommended)).frame(minHeight: 44).contentShape(Rectangle())
                }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("home.start.download")
            }
        }
        .padding(.top, 12)
    }

    private func primary(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).prominentLabel() }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier(id)
    }

    private func signIn() {
        isSigningIn = true
        Task {
            do {
                try await app.account.signIn(mode: .signIn)
                await models.refresh()
            } catch {
                onError(error.localizedDescription)
            }
            isSigningIn = false
        }
    }
}

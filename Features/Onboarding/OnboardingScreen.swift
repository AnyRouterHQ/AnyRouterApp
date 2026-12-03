import SwiftUI

struct OnboardingScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    var onFinish: () -> Void

    @State private var authorizing = false
    @State private var failure: String?
    @State private var showsLocalStep = false

    private var appleAvailable: Bool { models.models.contains { $0.source == .apple && $0.isInstalled } }
    private var signedIn: Bool { app.account.state.isSignedIn }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 12) {
                    ARLogoMark(size: 64).foregroundStyle(.primary).accessibilityHidden(true)
                    Text("AnyRouter").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("One chat for models on your device and in the cloud.")
                        .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Spacer()
                VStack(spacing: 12) {
                    if let failure {
                        Text(failure).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Button { signedIn ? finishWithCloud() : authorize(.signIn) } label: {
                        Group {
                            if authorizing {
                                HStack(spacing: 8) { ProgressView(); Text("Opening AnyRouter…") }
                            } else {
                                Text("Log in to AnyRouter")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .prominentLabel()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(authorizing)
                    .accessibilityIdentifier("onboarding.signIn")
                    Button("Use local models only") { useOnDevice() }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                        .disabled(authorizing)
                        .accessibilityIdentifier("onboarding.onDevice")
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: Self.readableWidth)
            .frame(maxWidth: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsLocalStep) { OnboardingLocalStep(onFinish: onFinish) }
        }
    }

    private static let readableWidth: CGFloat = 560

    /// Opens the web sheet. A new account comes back signed in: the sheet ends at the same consent step as
    /// sign-in, so there is no second login. The email can be verified later (see Settings).
    private func authorize(_ mode: AuthMode) {
        guard !authorizing else { return }
        failure = nil
        authorizing = true
        Task {
            do {
                try await app.account.signIn(mode: mode)
            } catch let error as AnyRouterAccountAdapter.SignInFailed where error.isBusy {
                failure = "AnyRouter is busy. Try again in a moment."
            } catch {
                failure = error.localizedDescription
            }
            authorizing = false
            guard failure == nil, app.account.state.isSignedIn else { return }
            // The model picker reads the plan from the summary.
            await app.account.refreshSummary()
            await finish(.cloud)
        }
    }

    private func useOnDevice() {
        switch OnboardingLogic.onDeviceRoute(appleAvailable: appleAvailable) {
        case .chat(let choice): Task { await finish(choice) }
        case .pickLocal: showsLocalStep = true
        }
    }

    private func finishWithCloud() { Task { await finish(.cloud) } }

    private func finish(_ choice: OnboardingLogic.Choice) async {
        await models.refresh()
        if let id = OnboardingLogic.modelID(for: choice, models: models.models, local: nil) {
            models.select(modelID: id)
        }
        onFinish()
    }
}

#Preview("Onboarding") {
    let state = AppState()
    return OnboardingScreen {}
        .environment(state)
        .environment(state.models)
}

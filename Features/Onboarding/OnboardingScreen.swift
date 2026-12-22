import SwiftUI

struct OnboardingScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    var onFinish: () -> Void

    @State private var authorizing = false
    @State private var failure: String?
    @State private var showsSignIn = false
    @State private var showsLocalStep = false
    /// The way in the user chose, until its model is listed.
    @State private var waitingFor: OnboardingLogic.Choice?
    /// The user went on without an account while a sign-in was still running, so it must not pull them back.
    @State private var leftSignIn = false

    private var appleAvailable: Bool { models.models.contains { $0.source == .apple && $0.isInstalled } }
    private var signedIn: Bool { app.account.state.isSignedIn }
    private var isReady: Bool {
        guard let waitingFor else { return false }
        return OnboardingLogic.isReady(waitingFor, models: models.models, local: nil)
    }

    var body: some View {
        NavigationStack {
            welcomePage
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(maxWidth: Self.readableWidth)
                .frame(maxWidth: .infinity)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $showsSignIn) {
                    signInPage
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                        .frame(maxWidth: Self.readableWidth)
                        .frame(maxWidth: .infinity)
                        .navigationDestination(isPresented: $showsLocalStep) { OnboardingLocalStep(onFinish: onFinish) }
                }
        }
        .onChange(of: isReady) { if isReady { open() } }
    }

    /// One page, no carousel: what the app is, in three rows, and one button.
    private var welcomePage: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 12) {
                ARLogoMark(size: 64).foregroundStyle(.primary).accessibilityHidden(true)
                Text("Welcome to AnyRouter").font(.largeTitle.bold()).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 24) {
                ForEach(OnboardingLogic.welcomeRows, id: \.title) { row in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(.headline)
                            Text(row.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: row.symbol).font(.title).foregroundStyle(.tint).frame(minWidth: 40)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 40)
            Spacer()
            VStack(spacing: 12) {
                Text("You can start without an account.").font(.footnote).foregroundStyle(.secondary)
                Button { showsSignIn = true } label: { Text("Continue").frame(maxWidth: .infinity).prominentLabel() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("onboarding.continue")
            }
        }
    }

    /// Sign-in is optional: the plain button starts the app on this device.
    private var signInPage: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "cloud").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
                Text("Sign in for cloud models").font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text("Sign-in opens a secure sheet. Your key is stored in the Keychain.")
                    .font(.body).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
            Spacer()
            VStack(spacing: 12) {
                if let failure {
                    Text(failure).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                if waitingFor == nil {
                    waysIn
                } else {
                    ProgressView("Loading your models…").accessibilityIdentifier("onboarding.loading")
                    StartNowButton {
                        waitingFor = nil
                        onFinish()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var waysIn: some View {
        Button { signedIn ? load(.cloud) : authorize(.signIn) } label: {
            Group {
                if authorizing {
                    HStack(spacing: 8) { ProgressView(); Text("Opening AnyRouter…") }
                } else {
                    Text("Sign in with AnyRouter")
                }
            }
            .frame(maxWidth: .infinity)
            .prominentLabel()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(authorizing)
        .accessibilityIdentifier("onboarding.signIn")
        Button("Use on-device only") { useOnDevice() }
            .buttonStyle(.borderless)
            .frame(minHeight: 44)
            .accessibilityIdentifier("onboarding.onDevice")
    }

    private static let readableWidth: CGFloat = 560

    /// Opens the web sheet. A new account comes back signed in: the sheet ends at the same consent step as
    /// sign-in, so there is no second login. The email can be verified later (see Settings).
    private func authorize(_ mode: AuthMode) {
        guard !authorizing else { return }
        failure = nil
        authorizing = true
        leftSignIn = false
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
            // The model picker reads the plan from the summary; the chat does not wait for it.
            Task { await app.account.refreshSummary() }
            if leftSignIn { await models.refresh() } else { load(.cloud) }
        }
    }

    private func useOnDevice() {
        leftSignIn = true
        switch OnboardingLogic.onDeviceRoute(appleAvailable: appleAvailable) {
        case .chat(let choice): load(choice)
        case .pickLocal: showsLocalStep = true
        }
    }

    /// Opens the chat as soon as the chosen model is listed, or when the lists are in without it (no network).
    private func load(_ choice: OnboardingLogic.Choice) {
        waitingFor = choice
        Task {
            await models.refresh()
            if waitingFor != nil { open() }
        }
    }

    private func open() {
        guard let choice = waitingFor else { return }
        waitingFor = nil
        models.select(modelID: OnboardingLogic.modelID(for: choice, models: models.models, local: nil))
        onFinish()
    }
}

#Preview("Onboarding") {
    let state = AppState()
    return OnboardingScreen {}
        .environment(state)
        .environment(state.models)
}

import SwiftUI

struct CloudSignInPage: View {
    let model: ModelDescriptor
    let error: String?
    let isWorking: Bool
    let signIn: (AuthMode) -> Void
    let notNow: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                SignInCard(
                    title: "Sign in to use \(model.shortName)",
                    message: "AnyRouter is one account for hundreds of cloud models, with automatic failover when one is down.",
                    error: error, isWorking: isWorking, signIn: signIn)
                Button(action: notNow) { Text("Not now").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.borderless)
                    .disabled(isWorking)
                    .accessibilityIdentifier("cloud-signin.not-now")
            }
            .padding()
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
    }
}

import Testing
@testable import AnyRouter

/// The one-time question before a cloud send (App Review 5.1.2(i)): only cloud models ask, and only until the person agrees.
@MainActor
struct CloudConsentLogicTests {
    @Test func onlyACloudModelAsksAndOnlyUntilAgreed() {
        #expect(CloudConsentLogic.needsConsent(source: .anyrouter, accepted: false))
        #expect(!CloudConsentLogic.needsConsent(source: .anyrouter, accepted: true))
        for source: ModelSource in [.apple, .gguf, .mlx] {
            #expect(!CloudConsentLogic.needsConsent(source: source, accepted: false))
        }
        #expect(!CloudConsentLogic.needsConsent(source: nil, accepted: false))
    }

    @Test func theQuestionNamesWhereMessagesGo() {
        #expect(CloudConsentLogic.message.contains("AnyRouter"))
        #expect(CloudConsentLogic.message.contains("company that runs the model"))
        #expect(!CloudConsentLogic.title.isEmpty)
        #expect(CloudConsentLogic.allowTitle == "Allow")
    }

    @Test func theAnswerIsRememberedAndStartsUnasked() {
        let defaults = testDefaults()
        #expect(!AppSettings(defaults: defaults).cloudSharingAccepted)
        AppSettings(defaults: defaults).cloudSharingAccepted = true
        #expect(AppSettings(defaults: defaults).cloudSharingAccepted)
    }
}

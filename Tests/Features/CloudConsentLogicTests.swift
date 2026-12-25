import Foundation
import SwiftData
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

    @Test func appleIsAskedAboutApartAndByName() {
        let settings = AppSettings(defaults: testDefaults())
        let pcc = testModel(id: ApplePCCLogic.modelID), cloud = testModel(id: "anyrouter/auto", source: .anyrouter)
        #expect(settings.consentNeeded(for: pcc) == .apple && settings.consentNeeded(for: cloud) == .anyRouter)
        #expect(settings.consentNeeded(for: testModel()) == nil, "it runs on the device")
        #expect(settings.consentNeeded(for: nil) == nil)
        settings.allow(.anyRouter)
        #expect(settings.consentNeeded(for: cloud) == nil && settings.consentNeeded(for: pcc) == .apple, "a yes to one is no yes to the other")
        settings.allow(.apple)
        #expect(settings.consentNeeded(for: pcc) == nil)

        let apple = CloudConsentLogic.Receiver.apple, anyRouter = CloudConsentLogic.Receiver.anyRouter
        #expect(apple.title.contains("Apple") && apple.message.contains("Apple's Private Cloud Compute"))
        #expect(anyRouter.title == CloudConsentLogic.title && anyRouter.message == CloudConsentLogic.message)
    }

    private func chatWithApplesCloud() async throws -> ChatViewModel {
        var engine = ScriptedEngine(models: [testModel(id: ApplePCCLogic.modelID)])
        engine.numberedReplies = true
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        return ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models, isOnline: { true })
    }

    @Test func applesCloudGetsNothingBeforeThePersonAllowedIt() async throws {
        let vm = try await chatWithApplesCloud()
        vm.input = "Which train?"
        let refused = vm.send()
        #expect(refused == nil && vm.messages.isEmpty && vm.input == "Which train?", "the words stay in the composer")
        let held = try #require(vm.heldSend)
        vm.heldSend = nil
        vm.settings.allow(.apple)
        vm.sendHeld(held)
        #expect(await waitUntil { vm.messages.count == 2 && vm.phase == .idle })
        #expect(vm.heldSend == nil && vm.messages.map(\.content) == ["Which train?", "reply 1"])
    }

    @Test func aNewReplyAsksAgainOnceTheAnswerIsTakenBack() async throws {
        let vm = try await chatWithApplesCloud()
        vm.settings.allow(.apple)
        vm.input = "Which train?"
        await vm.send()?.value
        vm.settings.appleCloudAccepted = false
        let refused = vm.regenerate()
        #expect(refused == nil && vm.messages.map(\.content) == ["Which train?", "reply 1"], "the reply is still there")
        let held = try #require(vm.heldSend)
        vm.settings.allow(.apple)
        vm.sendHeld(held)
        #expect(await waitUntil { vm.messages.last?.content == "reply 2" && vm.phase == .idle })
    }

    @Test func theAnswerIsRememberedAndStartsUnasked() {
        let defaults = testDefaults()
        #expect(!AppSettings(defaults: defaults).cloudSharingAccepted)
        AppSettings(defaults: defaults).cloudSharingAccepted = true
        #expect(AppSettings(defaults: defaults).cloudSharingAccepted)
    }
}

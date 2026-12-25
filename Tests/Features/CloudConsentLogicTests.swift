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
        let settings = AppSettings(defaults: testDefaults(agreesToCloud: false))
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

    @Test func aRefusalNamesTheSwitch() {
        let settings = AppSettings(defaults: testDefaults(agreesToCloud: false))
        #expect(settings.cloudRefusal(for: testModel()) == nil)
        for id in [ApplePCCLogic.modelID, "anyrouter/auto"] {
            let model = testModel(id: id, source: id == ApplePCCLogic.modelID ? .apple : .anyrouter)
            guard let refusal = settings.cloudRefusal(for: model) else { Issue.record("\(id) is a cloud model"); continue }
            #expect(refusal.message.contains(refusal.receiver.switchTitle) && refusal.errorDescription == refusal.message)
            #expect(String(localized: refusal.localizedStringResource) == refusal.message)
        }
        #expect(CloudConsentLogic.Receiver.apple.switchTitle != CloudConsentLogic.Receiver.anyRouter.switchTitle)
    }

    // MARK: - Every way a chat sends

    /// A new chat with a cloud model that the person has not been asked about.
    private func chat(_ receiver: CloudConsentLogic.Receiver) async throws -> ChatViewModel {
        let model = receiver == .apple ? testModel(id: ApplePCCLogic.modelID) : testModel(id: "anyrouter/one", source: .anyrouter)
        var engine = ScriptedEngine(source: model.source, models: [model])
        engine.numberedReplies = true
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        return ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults(agreesToCloud: false)), models: models, isOnline: { true })
    }

    private func takeBack(_ receiver: CloudConsentLogic.Receiver, in vm: ChatViewModel) {
        if receiver == .apple { vm.settings.appleCloudAccepted = false } else { vm.settings.cloudSharingAccepted = false }
    }

    /// What the Allow button does.
    private func allow(_ receiver: CloudConsentLogic.Receiver, in vm: ChatViewModel) throws {
        let held = try #require(vm.heldSend)
        vm.heldSend = nil
        vm.settings.allow(receiver)
        vm.sendHeld(held)
    }

    @Test(arguments: [CloudConsentLogic.Receiver.apple, .anyRouter])
    func aMessageWaitsForTheAnswer(receiver: CloudConsentLogic.Receiver) async throws {
        let vm = try await chat(receiver)
        vm.input = "Which train?"
        let refused = vm.send()
        #expect(refused == nil && vm.messages.isEmpty && vm.input == "Which train?", "the words stay in the composer")
        try allow(receiver, in: vm)
        #expect(await waitUntil { vm.messages.count == 2 && vm.phase == .idle })
        #expect(vm.heldSend == nil && vm.messages.map(\.content) == ["Which train?", "reply 1"])
    }

    @Test(arguments: [CloudConsentLogic.Receiver.apple, .anyRouter])
    func aYesIsNotAskedForAgain(receiver: CloudConsentLogic.Receiver) async throws {
        let vm = try await chat(receiver)
        vm.settings.allow(receiver)
        vm.input = "Which train?"
        await vm.send()?.value
        await vm.regenerate()?.value
        #expect(vm.heldSend == nil && vm.messages.count == 2)
    }

    @Test(arguments: [CloudConsentLogic.Receiver.apple, .anyRouter])
    func aRequestFromOutsideWaitsForTheAnswer(receiver: CloudConsentLogic.Receiver) async throws {
        let vm = try await chat(receiver)
        let refused = vm.start(InboundChat(text: "Which train?", sendNow: true), preset: nil)
        #expect(refused == nil && vm.messages.isEmpty)
        try allow(receiver, in: vm)
        #expect(await waitUntil { vm.messages.count == 2 && vm.phase == .idle })
    }

    @Test(arguments: [CloudConsentLogic.Receiver.apple, .anyRouter])
    func aNewReplyWaitsForTheAnswer(receiver: CloudConsentLogic.Receiver) async throws {
        let vm = try await chat(receiver)
        vm.settings.allow(receiver)
        vm.input = "Which train?"
        await vm.send()?.value
        takeBack(receiver, in: vm)
        let refused = vm.regenerate()
        #expect(refused == nil && vm.messages.map(\.content) == ["Which train?", "reply 1"], "the reply is still there")
        try allow(receiver, in: vm)
        // The title may have asked the model in between, so the number is open.
        #expect(await waitUntil { vm.messages.count == 2 && vm.messages.last?.content != "reply 1" && vm.phase == .idle })
    }

    @Test(arguments: [CloudConsentLogic.Receiver.apple, .anyRouter])
    func aQueuedMessageWaitsForTheAnswer(receiver: CloudConsentLogic.Receiver) async throws {
        let vm = try await chat(receiver)
        vm.settings.allow(receiver)
        vm.input = "one"
        _ = try #require(vm.send())
        vm.input = "two"
        vm.enqueue()
        takeBack(receiver, in: vm)
        #expect(await waitUntil { vm.heldSend != nil && vm.phase == .idle })
        #expect(vm.messages.count == 2 && vm.queue.items.map(\.text) == ["two"], "it stays in the queue")
        try allow(receiver, in: vm)
        #expect(await waitUntil { vm.messages.count == 4 && vm.phase == .idle })
        try #require(vm.messages.count > 2)
        #expect(vm.messages[2].content == "two" && vm.queue.isEmpty)
    }

    @Test func theAnswerIsRememberedAndStartsUnasked() {
        let defaults = testDefaults(agreesToCloud: false)
        #expect(!AppSettings(defaults: defaults).cloudSharingAccepted)
        AppSettings(defaults: defaults).cloudSharingAccepted = true
        #expect(AppSettings(defaults: defaults).cloudSharingAccepted)
    }
}

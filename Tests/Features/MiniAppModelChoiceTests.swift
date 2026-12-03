import Foundation
import Testing
@testable import AnyRouter

/// Which model a mini app runs: the person's pick, then the app's preferred and fallback models, and only models that
/// meet the app's requirement and can run now.
struct MiniAppModelChoiceTests {
    private let apple = testModel(id: "apple/foundation")
    private let auto = testModel(id: "anyrouter/anyrouter/auto", source: .anyrouter)
    private let free = testDecision("anyrouter/decision")
    private let sees = testDecision("google/gemini-decision-1", vision: true)

    private func choose(
        _ ids: [String?], requirement: ModelRequirement, chat: [ModelDescriptor] = [], decision: [ModelDescriptor] = []
    ) -> ModelDescriptor? {
        MiniAppModelChoice.choose(ids, from: requirement.models([.chat: chat, .decision: decision], kind: requirement.kinds[0]))
    }

    @Test func thePersonsPickWinsOverTheAppsModels() {
        let pick = choose(["google/gemini-decision-1", "anyrouter/decision"], requirement: .decision(), decision: [free, sees])
        #expect(pick == sees)
    }

    @Test func aMissingPreferredModelFallsToTheFallback() {
        let pick = choose([nil, "x/gone", "anyrouter/decision"], requirement: .decision(), decision: [sees, free])
        #expect(pick == free)
    }

    @Test func withNeitherListedTheFirstModelThatRunsIsUsed() {
        #expect(choose(["x/gone", "y/gone"], requirement: .decision(), decision: [sees, free]) == sees)
    }

    /// Signed out no cloud model is usable: Decisions has nothing to run, Extract runs on the device.
    @Test func signedOutDecisionsHaveNoModelAndExtractUsesTheDevice() {
        var lockedDecision = free
        lockedDecision.isInstalled = false
        var lockedAuto = auto
        lockedAuto.isInstalled = false
        #expect(choose(["anyrouter/decision"], requirement: .decision(), decision: [lockedDecision]) == nil)
        #expect(choose(["anyrouter/auto", "apple/foundation"], requirement: .chat, chat: [lockedAuto, apple]) == apple)
    }

    /// A photo is attached and no model reads photos: nothing is chosen, so Run asks for a model.
    @Test func aPhotoWithNoVisionModelChoosesNothing() {
        #expect(choose(["anyrouter/decision"], requirement: .decision(requiredInputs: [.image]), decision: [free]) == nil)
    }

    /// A text-only pick is skipped while a photo is attached, not replaced.
    @Test func aPickThatCannotReadThePhotoIsSkipped() {
        let ids = ["anyrouter/decision", "google/gemini-decision-1"]
        #expect(choose(ids, requirement: .decision(requiredInputs: [.image]), decision: [free, sees]) == sees)
        #expect(choose(ids, requirement: .decision(), decision: [free, sees]) == free)
    }

    /// The chat's requirement keeps the chat's list exactly; a decision requirement never offers a chat or local model.
    @Test func theChatRequirementListsEveryChatModelAndDecisionsOnlyDecisionModels() {
        let lists: [ModelKind: [ModelDescriptor]] = [.chat: [apple, auto], .decision: [free, sees]]
        let requirement = ModelRequirement.chat
        #expect(requirement.models(lists, kind: .chat) == [apple, auto])
        #expect(requirement.models(lists, kind: .decision).isEmpty, "a kind the requirement does not allow lists nothing")
        #expect(requirement.allowsLocal)
        #expect(ModelRequirement.decision().models(lists, kind: .decision) == [free, sees])
        #expect(ModelRequirement.decision(requiredInputs: [.image]).models(lists, kind: .decision) == [sees])
        #expect(ModelRequirement.decision().models([:], kind: .decision).isEmpty)
        #expect(!ModelRequirement.decision().allowsLocal)
    }

    /// Without known inputs (local models, older cached lists) only an image requirement can be met, by the vision tag.
    @Test func unknownInputsMeetOnlyAnImageRequirementAndOnlyWithVision() {
        #expect(ModelRequirement.decision().accepts(free))
        #expect(!ModelRequirement.decision(requiredInputs: [.image]).accepts(free))
        #expect(ModelRequirement.decision(requiredInputs: [.image]).accepts(sees))
        #expect(!ModelRequirement.decision(requiredInputs: [.audio]).accepts(sees))
        var listen = free
        listen.inputModalities = [.text, .audio]
        #expect(ModelRequirement.decision(requiredInputs: [.audio]).accepts(listen))
        #expect(!ModelRequirement.decision(requiredInputs: [.image, .audio]).accepts(listen))
    }

    /// A requirement that allows several kinds lists each kind from its own list, the first kind by default.
    @MainActor @Test func aMultiKindRequirementListsEachKind() {
        let image = testModel(id: "anyrouter/example/image-1", source: .anyrouter)
        let requirement = ModelRequirement(kinds: [.chat, .image])
        let lists: [ModelKind: [ModelDescriptor]] = [.chat: [apple], .image: [image], .decision: [free]]
        #expect(requirement.models(lists, kind: .chat) == [apple])
        #expect(requirement.models(lists, kind: .image) == [image])
        #expect(requirement.models(lists, kind: .decision).isEmpty)
        #expect(requirement.allowsLocal)
        let store = ModelStore(registry: ModelRegistry(), defaults: testDefaults())
        #expect(store.listed(for: requirement).isEmpty && store.listed(for: requirement, kind: .image).isEmpty)
    }

    @Test func picksAreSavedPerAppAsWireIDs() {
        let picks = MiniAppModelPicks(defaults: testDefaults())
        picks.remember(sees, for: "decisions.traffic-sign")
        #expect(picks.pick(for: "decisions.traffic-sign") == "google/gemini-decision-1")
        #expect(picks.pick(for: "extract") == nil)
    }
}

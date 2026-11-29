import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// A preset names a bundled skill; its steps go with that preset's message on every model source, and every bundled skill
/// is short enough for the smallest model to read whole.
@MainActor
struct PresetSkillTests {
    private func bundledPresets() throws -> [PromptPreset] {
        try PresetStore.bundled(bundle: Bundle(for: PresetStore.self))
    }

    @Test func everyBundledSkillIsShortEnoughForTheSmallestDeviceAndKeepsItsStepsOnOneLine() {
        let smallest = PromptBudget(profile: 120, memoryHits: 150, skillSteps: 250)
        let apple = PromptBudget.forModel(testModel(id: "apple/foundation", source: .apple))
        #expect(apple.skillSteps >= smallest.skillSteps)
        for skill in SkillLogic.bundled {
            let tokens = TokenCountLogic.estimate(SkillLogic.guidance(skill))
            #expect(tokens <= SkillLogic.maxGuidanceTokens, "\(skill.name) takes \(tokens)")
            #expect(SkillLogic.maxGuidanceTokens <= smallest.skillSteps)
            #expect(SkillPickLogic.preset(skill.name, budget: smallest.skillSteps) != nil, "\(skill.name) fits the device budget")
            for (index, line) in skill.body.split(separator: "\n").enumerated() {
                #expect(line.hasPrefix("\(index + 1). "), "\(skill.name) step \(index + 1) is numbered and on one line")
            }
        }
    }

    @Test func theWholeBundledIndexFitsTheCloudBudgetWithRoomForTheUsersSkills() throws {
        let cloud = PromptBudget.forModel(testModel(id: "anyrouter/test", source: .anyrouter)).skills
        let index = try #require(SkillLogic.index(SkillLogic.bundled, budget: cloud))
        for skill in SkillLogic.bundled { #expect(index.contains("- \(skill.name): ")) }
        #expect(TokenCountLogic.estimate(index) <= cloud / 2)
    }

    @Test func theNewSkillsExistAndEveryPresetSkillNamesABundledOne() throws {
        let names = Set(SkillLogic.bundled.map(\.name))
        for name in ["read-link", "analyze-content", "digest-content", "build-artifact"] { #expect(names.contains(name)) }
        let linked = try bundledPresets().filter { $0.skill != nil }
        #expect(linked.count >= 10)
        for preset in linked { #expect(names.contains(preset.skill ?? ""), "\(preset.id) names \(preset.skill ?? "")") }
        let byID = Dictionary(uniqueKeysWithValues: try bundledPresets().map { ($0.id, $0) })
        #expect(byID["summarize-link"]?.skill == "read-link")
        #expect(byID["analyze-this"]?.skill == "analyze-content")
        #expect(byID["build-page"]?.skill == "build-artifact")
    }

    @Test func aPresetSkillIsDecodedWhenThereAndNilWhenNot() throws {
        let with = Data(##"[{"id":"a","title":"A","prompt":"P","category":"write","symbol":"sparkles","skill":"read-link"}]"##.utf8)
        let without = Data(##"[{"id":"a","title":"A","prompt":"P","category":"write","symbol":"sparkles"}]"##.utf8)
        #expect(try JSONDecoder().decode([PromptPreset].self, from: with).first?.skill == "read-link")
        #expect(try JSONDecoder().decode([PromptPreset].self, from: without).first?.skill == nil)
    }

    @Test func aPresetSkillFitsOrIsDroppedAndNeverMatchesByWords() {
        let steps = SkillLogic.guidance(SkillLogic.bundled.first { $0.name == "read-link" }!)
        #expect(SkillPickLogic.preset("read-link", budget: 400) == steps)
        #expect(SkillPickLogic.preset("read-link", budget: 10) == nil, "steps too long for the budget are left out")
        #expect(SkillPickLogic.preset("no-such-skill", budget: 400) == nil)
        #expect(SkillPickLogic.preset(nil, budget: 400) == nil)
        #expect(SkillPickLogic.presetName(in: "Earlier.\n\n" + steps) == "read-link")
        #expect(SkillPickLogic.presetName(in: "Plain context") == nil && SkillPickLogic.presetName(in: nil) == nil)
    }

    // MARK: - The send

    @MainActor
    private struct Rig {
        let engine: ScriptedEngine
        let chat: ChatViewModel
        var lastQuestion: String? { engine.messagesSeen.lastTexts.last }
        func send(_ text: String) async {
            chat.input = text
            await chat.send()?.value
        }
    }

    private func rig(source: ModelSource, id: String) async throws -> Rig {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let engine = ScriptedEngine(source: source, models: [testModel(id: id, source: source)], chunks: ["ok"])
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let chat = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
        return Rig(engine: engine, chat: chat)
    }

    private let preset = PromptPreset(
        id: "x", title: "Read a page", prompt: "Open https://example.org/a", category: .learn, symbol: "link", skill: "read-link")
    private var steps: String { SkillLogic.guidance(SkillLogic.bundled.first { $0.name == "read-link" }!) }

    @Test(arguments: [
        (ModelSource.apple, "apple/foundation"), (.gguf, "gguf/test"), (.mlx, "mlx/test"), (.anyrouter, "anyrouter/test"),
    ])
    func aPresetSendCarriesItsSkillOnEveryModelSourceAndOnlyOnce(source: ModelSource, id: String) async throws {
        let r = try await rig(source: source, id: id)
        await r.chat.sendNow(preset)?.value
        #expect(r.lastQuestion == steps + "\n\n" + preset.prompt)
        #expect(r.chat.messages.first?.content == preset.prompt, "the saved question stays as typed")
        #expect(r.chat.messages.first?.injectedContext == steps)
        await r.send("Hello")
        #expect(r.lastQuestion == "Hello", "the skill was for one send")
    }

    @Test func aSkillOfAPresetNeedsNoToolsAndDoesNotWaitForWordsToMatch() async throws {
        let r = try await rig(source: .apple, id: "apple/foundation")
        r.chat.setToolsEnabled(false)
        r.chat.usePreset(preset)
        await r.chat.send()?.value
        #expect(r.lastQuestion == steps + "\n\n" + preset.prompt)
    }

    @Test func emptyingTheComposerDropsTheSkill() async throws {
        let r = try await rig(source: .gguf, id: "gguf/test")
        r.chat.usePreset(preset)
        r.chat.inputChanged(from: preset.prompt, to: "")
        await r.send("Hello")
        #expect(r.lastQuestion == "Hello")
    }

    @Test func aRegeneratedReplyGetsTheSkillAgain() async throws {
        let r = try await rig(source: .mlx, id: "mlx/test")
        await r.chat.sendNow(preset)?.value
        await r.chat.regenerate()?.value
        #expect(r.lastQuestion == steps + "\n\n" + preset.prompt)
    }

    @Test func aPresetWithoutASkillFallsBackToTheWordMatch() async throws {
        let r = try await rig(source: .apple, id: "apple/foundation")
        let plain = PromptPreset(id: "p", title: "Trip", prompt: "Plan a trip to Da Lat", category: .plan, symbol: "map")
        await r.chat.sendNow(plain)?.value
        #expect(r.lastQuestion == SkillLogic.guidance(SkillLogic.bundled[0]) + "\n\nPlan a trip to Da Lat")
    }
}

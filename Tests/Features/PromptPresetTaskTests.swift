import Foundation
import Testing
@testable import AnyRouter

/// The task flag is data: a preset saved before it existed still loads as a chat preset, and the bundled task starters
/// are the ones Task mode offers.
@MainActor
struct PromptPresetTaskTests {
    @Test func aPresetWithoutTheTaskKeyIsAChatPreset() throws {
        let json = #"{"id":"a","title":"A","prompt":"P","category":"write","symbol":"sparkles"}"#
        #expect(try JSONDecoder().decode(PromptPreset.self, from: Data(json.utf8)).task == false)
        let task = #"{"id":"a","title":"A","prompt":"P","category":"write","symbol":"sparkles","task":true}"#
        #expect(try JSONDecoder().decode(PromptPreset.self, from: Data(task.utf8)).task)
    }

    @Test func theBundledTaskStartersAreThreeWithABlank() throws {
        let tasks = try PresetStore.bundled(bundle: Bundle(for: PresetStore.self)).filter(\.task)
        #expect(tasks.map(\.id) == ["research-web", "compare-products", "plan-trip"])
        for preset in tasks {
            #expect(ComposerSuggestionLogic.placeholderRange(in: preset.prompt) != nil, "\(preset.id) has a blank")
            #expect(!ComposerSuggestionLogic.starterPresetIDs.contains(preset.id), "\(preset.id) is not a chat starter")
        }
    }
}

import Foundation
import Testing
@testable import AnyRouter

struct MemoryProfileLogicTests {
    private func item(_ text: String, _ kind: MemoryKind, scope: MemoryScope = .everywhere, at seconds: Double = 0) -> MemoryProfileLogic.Item {
        MemoryProfileLogic.Item(id: UUID(), kind: kind, text: text, scope: scope, createdAt: Date(timeIntervalSince1970: seconds))
    }

    @Test func pinnedNotesComeFirstThenPreferencesThenAboutYouNewestFirstAndFactsWaitForRecall() {
        let older = item("I live in Hue.", .profile, at: 1)
        let newer = item("My name is Lan.", .profile, at: 2)
        let preference = item("Answer in Vietnamese.", .preference)
        let note = item("Call me by my first name.", .note)
        let fact = item("My dog is called Mochi.", .fact, at: 3)
        #expect(MemoryProfileLogic.frozen([older, newer, preference, note, fact]).map(\.id) == [note.id, preference.id, newer.id, older.id])
    }

    @Test func theProfileIsOneLinePerItemUnderTheHeading() {
        let preference = item("Answer in Vietnamese.", .preference)
        let text = MemoryProfileLogic.render([preference], frozen: MemoryProfileLogic.frozen([preference]), toCloud: false, deviceMemoriesInCloud: false, budget: 120)
        #expect(text == MemoryProfileLogic.heading + "\n- Answer in Vietnamese.")
    }

    @Test func anItemThatDoesNotFitIsLeftOutWholeAndASmallerOneStillGoesIn() {
        let long = item(String(repeating: "word ", count: 50), .note)
        let short = item("Short answers.", .preference)
        let budget = TokenCountLogic.estimate(MemoryProfileLogic.heading + "\n- Short answers.")
        let text = MemoryProfileLogic.render([long, short], frozen: MemoryProfileLogic.frozen([long, short]), toCloud: false, deviceMemoriesInCloud: false, budget: budget)
        #expect(text == MemoryProfileLogic.heading + "\n- Short answers.")
    }

    @Test func anItemDeletedSinceTheChatStartedLeavesAndNothingLeftMeansNoProfile() {
        let gone = MemoryProfileLogic.Frozen(id: UUID(), text: "Answer in Vietnamese.")
        #expect(MemoryProfileLogic.render([], frozen: [gone], toCloud: false, deviceMemoriesInCloud: false, budget: 120) == nil)
    }

    /// The chat keeps the text it started with, so its system message stays the same; the edit applies from the next chat.
    @Test func anItemEditedSinceTheChatStartedKeepsItsTextThen() {
        let before = item("Answer in short sentences.", .preference)
        let frozen = MemoryProfileLogic.frozen([before])
        let after = MemoryProfileLogic.Item(id: before.id, kind: .preference, text: "Answer in long sentences.", scope: .everywhere, createdAt: before.createdAt)
        let text = MemoryProfileLogic.render([after], frozen: frozen, toCloud: false, deviceMemoriesInCloud: false, budget: 120)
        #expect(text == MemoryProfileLogic.heading + "\n- Answer in short sentences.")
    }

    @Test func itemsFromOnDeviceChatsReachCloudModelsOnlyWithTheSwitch() {
        #expect(MemoryProfileLogic.allows(.deviceOnly, toCloud: false, deviceMemoriesInCloud: false))
        #expect(MemoryProfileLogic.allows(.deviceOnly, toCloud: false, deviceMemoriesInCloud: false))
        #expect(!MemoryProfileLogic.allows(.deviceOnly, toCloud: true, deviceMemoriesInCloud: false))
        #expect(MemoryProfileLogic.allows(.deviceOnly, toCloud: true, deviceMemoriesInCloud: true))
        #expect(MemoryProfileLogic.allows(.everywhere, toCloud: true, deviceMemoriesInCloud: false))
        let private_ = item("I take insulin.", .profile, scope: .deviceOnly)
        #expect(MemoryProfileLogic.render([private_], frozen: MemoryProfileLogic.frozen([private_]), toCloud: true, deviceMemoriesInCloud: false, budget: 500) == nil)
    }

    /// PLAN D34: Apple Intelligence on Private Cloud Compute is cloud for memory scope. A memory the user kept to "this
    /// device" never reaches Apple's servers unless the user allowed device memories in cloud chats.
    @Test func privateCloudComputeIsCloudForDeviceOnlyMemories() {
        let pcc = ApplePCCLogic.descriptor(.available(contextSize: 32_768))
        let onDevice = testModel(id: "apple/foundation", source: .apple)
        #expect(MemoryProfileLogic.isCloud(pcc))
        #expect(!MemoryProfileLogic.isCloud(onDevice))
        #expect(MemoryProfileLogic.isCloud(testModel(id: "anyrouter/x", source: .anyrouter)))
        #expect(!MemoryProfileLogic.isCloud(testModel(id: "gguf/x", source: .gguf)))
        #expect(!MemoryProfileLogic.allows(.deviceOnly, toCloud: MemoryProfileLogic.isCloud(pcc), deviceMemoriesInCloud: false))
        #expect(MemoryProfileLogic.allows(.deviceOnly, toCloud: MemoryProfileLogic.isCloud(onDevice), deviceMemoriesInCloud: false))
        #expect(MemoryProfileLogic.allows(.everywhere, toCloud: MemoryProfileLogic.isCloud(pcc), deviceMemoriesInCloud: false))
    }
}

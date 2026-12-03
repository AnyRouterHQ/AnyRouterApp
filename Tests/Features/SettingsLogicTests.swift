import Foundation
import Testing
@testable import AnyRouter

struct SettingsLogicTests {
    @Test(arguments: [
        ("org/model", "org/model"),
        ("  org/model-GGUF  ", "org/model-GGUF"),
        ("https://huggingface.co/org/model", "org/model"),
        ("https://huggingface.co/org/model/tree/main", "org/model"),
        ("huggingface.co/org/model/", "org/model"),
    ])
    func parsesRepoIDs(input: String, expected: String) {
        #expect(SettingsLogic.parseRepo(input) == expected)
    }

    @Test(arguments: ["", "model", "org/", "/model", "org/mo del", "org/model?x=1", "../model"])
    func rejectsNonRepoInput(input: String) {
        #expect(SettingsLogic.parseRepo(input) == nil)
    }

    @Test func localModelsSubtitleSaysHowManyAndHowMuch() {
        #expect(SettingsLogic.localModelsSubtitle(installedCount: 3, usedBytes: 4_100_000_000) == "3 installed · 4.1 GB")
        #expect(SettingsLogic.localModelsSubtitle(installedCount: 1, usedBytes: 600_000_000) == "1 installed · 600 MB")
        #expect(SettingsLogic.localModelsSubtitle(installedCount: 0, usedBytes: 0) == nil)
    }

    @Test func anyRouterModelsSubtitleLeadsWithTheDefaultThenTheStarredCount() {
        #expect(SettingsLogic.anyRouterModelsSubtitle(defaultName: "AnyRouter", starredCount: 4) == "Default: AnyRouter")
        #expect(SettingsLogic.anyRouterModelsSubtitle(defaultName: nil, starredCount: 4) == "4 starred")
        #expect(SettingsLogic.anyRouterModelsSubtitle(defaultName: nil, starredCount: 0) == nil)
    }

    @Test func deleteAllConversationsSaysHowManyAndThatItCannotBeUndone() {
        #expect(SettingsLogic.deleteConversationsMessage(1) == "This deletes 1 conversation and its messages from this device. This can't be undone.")
        #expect(SettingsLogic.deleteConversationsMessage(12) == "This deletes 12 conversations and their messages from this device. This can't be undone.")
        #expect(SettingsLogic.conversationCountText(0) == "There are no conversations on this device.")
        #expect(SettingsLogic.conversationCountText(1) == "1 conversation is stored on this device.")
        #expect(SettingsLogic.conversationCountText(3) == "3 conversations are stored on this device.")
    }

    @Test func thePreviewLabelSaysWhatTheSwitchChanges() {
        #expect(SettingsLogic.responseDetailsPreviewLabel(true) == "Preview: a reply with the model, cost and speed under it")
        #expect(SettingsLogic.responseDetailsPreviewLabel(false) == "Preview: a reply with nothing under it but its actions")
    }

    @Test func licenseListCoversLinkedLibraries() {
        let names = LicenseNotice.all.map(\.name)
        #expect(names.contains("llama.cpp"))
        #expect(names.contains("MarkdownUI"))
        #expect(names.contains("SwiftMath"))
        // ClerkKitUI links Nuke and PhoneNumberKit into the app.
        #expect(names.contains("Clerk iOS SDK"))
        #expect(names.contains("Nuke"))
        #expect(names.contains("PhoneNumberKit"))
        #expect(LicenseNotice.all.allSatisfy { !$0.copyright.isEmpty && !$0.license.isEmpty })
    }

    // MARK: Diagnostics

    private let inkling = ModelMemoryProfile(
        fileBytes: 6_881_463_904, fullKVBytesPerToken: 16_384, windowKVBytesPerToken: 81_920, windowTokens: 1024,
        trainedContext: 1_048_576, activeFraction: 0.119, lazyBytes: 260_527_104)

    /// "Inkling still says not available": the operator's one Diagnostics screenshot must show which guess fired and
    /// with which numbers (the address-space probe, the streaming class, or the budget), never a bare "not available".
    @Test func theFitVerdictNamesTheRuleThatDoubtsAModelAndItsNumbers() {
        func verdict(_ memory: DeviceMemory) -> String {
            SettingsLogic.fitVerdict(FitPlanner.estimate(inkling, memory: memory), memory: memory)
        }
        #expect(verdict(DeviceClass.gb16.memory(.increased)) == "Runs in memory · 8,192 tokens")
        #expect(verdict(DeviceClass.gb12.memory(.increased)) == "Runs in memory, tight · 8,192 tokens")
        #expect(verdict(DeviceClass.gb12.memory(.standard)) == "Streams from storage · 8,192 tokens")
        #expect(verdict(DeviceClass.gb8.memory(.standard))
            == "May not load · streaming rule: needs a 12 GB class, this device has 8.0 GB installed (8 GB class)")
        var cramped = DeviceClass.gb12.memory(.standard)
        cramped.mappableBytes = 4_000_000_000
        #expect(verdict(cramped) == "May not load · address-space probe: the file is 6.9 GB, one mapping can take 4.0 GB")
        let dense = ModelMemoryProfile(fileBytes: 9_000_000_000, fullKVBytesPerToken: 100_000, trainedContext: 8192, activeFraction: nil)
        let small = DeviceClass.gb8.memory(.standard)
        #expect(SettingsLogic.fitVerdict(FitPlanner.estimate(dense, memory: small), memory: small)
            .hasPrefix("May not load · budget rule: needs ~"))
    }
}

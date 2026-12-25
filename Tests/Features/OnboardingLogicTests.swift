import Foundation
import Testing
@testable import AnyRouter

struct OnboardingLogicTests {
    private func entry(_ id: String, size: Int64?, fit: ModelFit = .fits) -> LocalModelEntry {
        var descriptor = testModel(id: id, source: .gguf)
        descriptor.sizeBytes = size
        return LocalModelEntry(descriptor: descriptor, summary: "", tags: [], fit: fit, isUserAdded: false)
    }

    @Test func recommendsFirstSmallModelThatFits() {
        let catalog = [entry("huge", size: 9_000_000_000), entry("small", size: 700_000_000), entry("tiny", size: 300_000_000)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "small")
    }

    @Test func aCatalogFlaggedModelComesFirstEvenWhenAnEarlierOneIsSmaller() {
        var flagged = entry("flagged", size: 1_200_000_000)
        flagged.isOnboarding = true
        let catalog = [entry("tiny", size: 300_000_000), flagged]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "flagged")
        flagged.fit = .wontFit
        #expect(OnboardingLogic.recommendedLocal(in: [entry("tiny", size: 300_000_000), flagged])?.id == "tiny", "a flagged model that will not fit is skipped")
    }

    /// The estimate is a guess: when it says nothing fits, the smallest model is still offered rather than none.
    @Test func whenNothingSeemsToFitTheSmallestIsStillOffered() {
        let catalog = [entry("big", size: 4_000_000_000, fit: .wontFit), entry("small", size: 900_000_000, fit: .wontFit)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "small")
    }

    @Test func skipsModelsThatWillNotFit() {
        let catalog = [entry("big-no", size: 500_000_000, fit: .wontFit), entry("ok", size: 800_000_000)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "ok")
    }

    @Test func skipsModelsThatCannotRunOnThisDevice() {
        var mlx = entry("mlx", size: 400_000_000)
        mlx.unavailableReason = "MLX needs a GPU"
        let catalog = [mlx, entry("gguf", size: 900_000_000)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "gguf")
    }

    @Test func fallsBackToSmallestWhenNothingIsSmall() {
        let catalog = [entry("b", size: 4_000_000_000), entry("a", size: 2_000_000_000)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "a")
        #expect(OnboardingLogic.recommendedLocal(in: []) == nil)
    }

    @Test func modelsWithoutAKnownSizeAreStillConsidered() {
        let catalog = [entry("unknown-a", size: nil), entry("unknown-b", size: nil)]
        #expect(OnboardingLogic.recommendedLocal(in: catalog)?.id == "unknown-a" || OnboardingLogic.recommendedLocal(in: catalog)?.id == "unknown-b")
        let mixed = [entry("unknown", size: nil), entry("sized", size: 4_000_000_000)]
        #expect(OnboardingLogic.recommendedLocal(in: mixed)?.id == "sized")
    }
}

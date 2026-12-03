import AppIntents
import Foundation
import Testing
import UniformTypeIdentifiers
import Vision
@testable import AnyRouter

private final class ReceiptFixtureAnchor {}

private func receiptFixture() throws -> Data {
    let url = try #require(Bundle(for: ReceiptFixtureAnchor.self).url(forResource: "receipt", withExtension: "png"))
    return try Data(contentsOf: url)
}

private func folded(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
}

@MainActor
struct ReadTextTests {
    // MARK: Pure logic

    @Test func languagesFollowThePreferredOrderAndOnlyKeepSupportedOnes() {
        #expect(OCRLogic.languages(supported: ["en-US", "fr-FR", "vi-VT"]) == ["vi-VT", "en-US"])
        #expect(OCRLogic.languages(supported: ["vi-VN", "en-US"]) == ["vi-VN", "en-US"], "the standard code works if a system uses it")
        #expect(OCRLogic.languages(supported: ["vi-VT", "vi-VN", "en-US"]) == ["vi-VT", "en-US"], "one Vietnamese code")
        #expect(OCRLogic.languages(supported: ["en-US", "fr-FR"]) == ["en-US"])
        #expect(OCRLogic.languages(supported: []).isEmpty)
    }

    @Test func documentRecognitionAsksForVietnameseThenEnglish() {
        #expect(OCRLogic.documentLanguageIndexes(codes: ["fr", "en", nil, "vi", "en"]) == [3, 1])
        #expect(OCRLogic.documentLanguageIndexes(codes: ["en"]) == [0])
        #expect(OCRLogic.documentLanguageIndexes(codes: ["fr", nil]).isEmpty)
    }

    @Test func photosAreJoinedWithABlankLine() {
        #expect(OCRLogic.join(["one", "two"]) == "one\n\ntwo")
    }

    // MARK: Vision on the fixture image

    @Test func visionOnThisSystemKnowsBothLanguagesWeAskFor() throws {
        // The real list, not a copy of it: a wrong code would be dropped by Vision without an error.
        let supported = try VNRecognizeTextRequest().supportedRecognitionLanguages()
        let languages = OCRLogic.languages(supported: supported)
        #expect(languages.count == 2, "Vietnamese and English must both be in Vision's list: \(supported)")
        #expect(languages.last == "en-US")
    }

    /// Every reader of a photo (Paper, Extract, an attachment, the Shortcuts action) goes through `VisionTextReader`.
    @Test func theReceiptPhotoIsRead() async throws {
        let text = try await VisionTextReader().read(try receiptFixture()).rendered
        #expect(text.contains("TOTAL"))
        #expect(text.contains("80,000"))
    }

    @Test func theLineByLineFallbackReadsTheReceiptToo() throws {
        let text = try #require(TextExtraction.ocr(try receiptFixture()))
        #expect(text.contains("TOTAL") && text.contains("80,000"))
        #expect(folded(text).contains("cam on"), "Vietnamese line: \(text)")
    }

    @Test func aPhotoWithoutTextReadsAsEmpty() async throws {
        #expect(try await VisionTextReader().read(pngData(width: 300, height: 200)).isEmpty)
    }

    // MARK: Attachments and Shortcuts

    @Test func thePresetsAPageIsSentToAreShipped() throws {
        let items = try PresetStore.bundled(bundle: Bundle(for: PresetStore.self))
        for id in [InboundPreset.translate, InboundPreset.summarize, "split-bill"] {
            #expect(items.contains { $0.id == id }, "\(id)")
        }
    }

    @Test func anAttachedPhotoKeepsTheTextTheReaderGives() async throws {
        let temp = TempAttachments()
        defer { temp.cleanup() }
        let attachment = try await AttachmentIngest.image(from: try receiptFixture(), filename: "receipt.png", store: temp.store)
        #expect(attachment.isOCR && attachment.extractedText?.contains("TOTAL") == true)
    }

    @Test func theShortcutsActionReadsAnImageOnThisDevice() async throws {
        let file = IntentFile(data: try receiptFixture(), filename: "receipt.png", type: .png)
        let result = try await ScanTextIntent(image: file).perform()
        let text: String? = result.value
        #expect(text?.contains("TOTAL") == true)
        let blank = IntentFile(data: pngData(width: 300, height: 200), filename: "blank.png", type: .png)
        await #expect(throws: PaperError.noText) { _ = try await ScanTextIntent(image: blank).perform() }
    }
}

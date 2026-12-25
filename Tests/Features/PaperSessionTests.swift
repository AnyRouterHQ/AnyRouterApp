import Foundation
import Testing
import UIKit
@testable import AnyRouter

private struct PageReader: ImageTextReading {
    var text = "device text"
    var failure: String?

    func read(_ image: Data) async throws -> ImageText {
        if let failure { throw TestFailure(message: failure) }
        return ImageText(text: text)
    }
}

/// What the session asked a model, in order.
@MainActor
private final class ModelCalls {
    var pages: [Data] = []
    var models: [String] = []
    var replies: [String]
    var failure: String?

    init(replies: [String]) { self.replies = replies }

    func answer(_ page: Data, _ model: ModelDescriptor) throws -> String {
        pages.append(page)
        models.append(model.id)
        if let failure { throw TestFailure(message: failure) }
        return replies.isEmpty ? "" : replies.removeFirst()
    }
}

private func photo(_ side: CGFloat = 40) -> Data {
    UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).pngData { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
}

private func pdf(_ text: String?) -> Data {
    UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 300)).pdfData { context in
        context.beginPage()
        text?.draw(at: CGPoint(x: 20, y: 20), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
    }
}

/// The Paper screen's state: which reader gets a page, what is kept of the answer, and that a page never reaches a
/// cloud model before the person agreed.
@MainActor
struct PaperSessionTests {
    private func vision(_ source: ModelSource) -> ModelDescriptor {
        var model = testModel(id: source == .anyrouter ? "anyrouter/acme/vision-1" : "apple/vision", source: source)
        model.capabilities = [.chat, .vision]
        return model
    }

    /// A session with one model that reads images (cloud unless said otherwise), or none.
    private func make(
        replies: [String] = [], model source: ModelSource? = .anyrouter, accepted: Bool = true, reader: PageReader = PageReader()
    ) async -> (PaperSession, ModelCalls, UserDefaults) {
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: source ?? .apple, models: source.map { [vision($0)] } ?? [testModel()]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let defaults = testDefaults()
        let session = PaperSession(picks: MiniAppModelPicks(defaults: defaults), defaults: defaults)
        let calls = ModelCalls(replies: replies)
        session.models = models
        session.deviceReader = reader
        session.askModel = { try calls.answer($0, $1) }
        session.cloudAccepted = { accepted }
        return (session, calls, defaults)
    }

    @Test func aModelGetsThePageAsAJPEGAndItsAnswerBecomesThePage() async {
        let (session, calls, _) = await make(replies: ["```markdown\n# Notes\n\\(x^2\\)\n```"])
        #expect(session.plan == .model(vision(.anyrouter)))
        await session.load(.images([photo()], name: "Scan"))
        #expect(session.errorMessage == nil)
        #expect(session.markdown == "# Notes\n$x^2$")
        #expect(session.hasPage && session.sourceName == "Scan" && session.phase == .idle)
        #expect(calls.models == ["anyrouter/acme/vision-1"])
        #expect(calls.pages.first?.prefix(2) == Data([0xFF, 0xD8]), "the model gets a JPEG, whatever the camera gave")
        #expect(session.previews.count == 1)
    }

    @Test func aPageIsWorkUntilItIsSavedAndAgainOnceItChanges() async {
        let (session, _, _) = await make(replies: ["one"])
        #expect(!session.hasWork)
        await session.load(.images([photo()], name: "Scan"))
        #expect(session.hasWork && !session.isSaved)
        session.savedText = session.markdown
        #expect(!session.hasWork && session.isSaved)
        session.markdown += "\nmore"
        #expect(session.hasWork)
    }

    @Test func severalPagesAreReadInOrderAndAPageWithoutTextIsLeftOut() async {
        let (session, calls, _) = await make(replies: ["one", "NO_TEXT", "three"])
        await session.load(.images([photo(), photo(), photo()], name: "3 photos"))
        #expect(session.markdown == "one\n\n---\n\nthree")
        #expect(calls.pages.count == 3 && session.note == nil)
    }

    @Test func onlySixPagesAreReadAndTheNoteSaysSo() async {
        let (session, calls, _) = await make(replies: Array(repeating: "p", count: 8))
        await session.load(.images(Array(repeating: photo(), count: 8), name: "Scan"))
        #expect(calls.pages.count == 6)
        #expect(session.note == "Only the first 6 pages were read.")
    }

    @Test func aModelThatFindsNoTextSaysSo() async {
        let (session, _, _) = await make(replies: ["NO_TEXT"])
        await session.load(.images([photo()], name: "Scan"))
        #expect(session.errorMessage == OCRLogic.noTextMessage)
        #expect(!session.hasPage && session.markdown.isEmpty && session.canReadAgain)
    }

    @Test func aModelFailureIsShownAndNothingIsKept() async {
        let (session, calls, _) = await make(replies: ["one"])
        calls.failure = "The model is busy."
        await session.load(.images([photo(), photo()], name: "Scan"))
        #expect(session.errorMessage == "The model is busy.")
        #expect(!session.hasPage && calls.pages.count == 1 && session.phase == .idle)
    }

    @Test func bytesThatAreNotAnImageCannotGoToAModel() async {
        let (session, calls, _) = await make(replies: ["one"])
        await session.load(.images([Data("not an image".utf8)], name: "Scan"))
        #expect(session.errorMessage == PaperError.unreadable.localizedDescription)
        #expect(calls.pages.isEmpty && session.previews.isEmpty)
    }

    @Test func theDeviceReaderKeepsThePageOnTheDevice() async {
        let (session, calls, defaults) = await make()
        session.use(.device)
        #expect(session.plan == .device && defaults.string(forKey: PaperSession.readerKey) == "device")
        await session.load(.images([Data("page".utf8)], name: "Photo"))
        #expect(session.markdown == "device text" && session.hasPage)
        #expect(calls.pages.isEmpty)
    }

    @Test func withoutAModelThatReadsImagesThePageIsReadOnTheDevice() async {
        let (session, calls, _) = await make(model: nil)
        #expect(session.resolvedModel == nil && session.plan == .device && session.reader == .model)
        await session.load(.images([Data("page".utf8)], name: "Photo"))
        #expect(session.markdown == "device text" && calls.pages.isEmpty)
    }

    /// The rule the screen's alert stands on: even if the alert were skipped, nothing is sent.
    @Test func aCloudModelGetsNothingBeforeThePersonAgreed() async {
        let (session, calls, _) = await make(replies: ["from the cloud"], accepted: false)
        #expect(session.plan == .askFirst(vision(.anyrouter)))
        await session.load(.images([Data("page".utf8)], name: "Photo"))
        #expect(calls.pages.isEmpty)
        #expect(session.markdown == "device text")
    }

    @Test func aModelOnTheDeviceNeedsNoConsent() async {
        let (session, calls, _) = await make(replies: ["local"], model: .apple, accepted: false)
        await session.load(.images([photo()], name: "Photo"))
        #expect(session.markdown == "local" && calls.models == ["apple/vision"])
    }

    @Test func aDeviceReadWithNoTextOrAFailureSaysSo() async {
        let (empty, _, _) = await make(reader: PageReader(text: " "))
        empty.use(.device)
        await empty.load(.images([Data("page".utf8)], name: "Photo"))
        #expect(empty.errorMessage == OCRLogic.noTextMessage && !empty.hasPage)

        let (failing, _, _) = await make(reader: PageReader(failure: "Vision is not available."))
        failing.use(.device)
        await failing.load(.images([Data("page".utf8)], name: "Photo"))
        #expect(failing.errorMessage == "Vision is not available.")
    }

    @Test func aPDFsOwnTextIsUsedOnTheDeviceAndAModelReadsItsPagesAsPictures() async {
        let (session, calls, _) = await make(replies: ["# From the picture"])
        session.use(.device)
        await session.load(.pdf(pdf("Invoice 42"), name: "invoice.pdf"))
        #expect(session.markdown.contains("Invoice 42") && session.sourceName == "invoice.pdf")
        #expect(calls.pages.isEmpty && session.previews.isEmpty)

        session.use(.model)
        await session.load(.pdf(pdf("Invoice 42"), name: "invoice.pdf"))
        #expect(session.markdown == "# From the picture")
        #expect(calls.pages.count == 1 && session.previews.count == 1)
    }

    @Test func aScannedPDFWithoutTextIsReadAsPicturesOnTheDevice() async {
        let (session, _, _) = await make()
        session.use(.device)
        await session.load(.pdf(pdf(nil), name: "scan.pdf"))
        #expect(session.markdown == "device text")
    }

    @Test func theReaderAndTheModelPickAreRemembered() async {
        let (session, _, defaults) = await make()
        #expect(session.reader == .model, "a model is the default: it is the reader that keeps formulas")
        session.use(.device)
        session.choose(vision(.anyrouter))
        let next = PaperSession(picks: MiniAppModelPicks(defaults: defaults), defaults: defaults)
        #expect(next.reader == .device)
        #expect(MiniAppModelPicks(defaults: defaults).pick(for: PaperLogic.pickKey) == vision(.anyrouter).wireID)
        #expect(next.resolvedModel == nil && next.plan == .device, "no model list yet")
    }

    @Test func aFileBecomesPagesAndOneThatCannotBeOpenedSaysSo() async throws {
        let (session, _, _) = await make()
        let folder = FileManager.default.temporaryDirectory.appending(path: "paper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = folder.appending(path: "page.png"), document = folder.appending(path: "notes.PDF")
        try photo().write(to: image)
        try pdf("x").write(to: document)
        #expect(session.source(file: image) == .images([try Data(contentsOf: image)], name: "page.png"))
        #expect(session.source(file: document) == .pdf(try Data(contentsOf: document), name: "notes.PDF"))
        #expect(session.errorMessage == nil && !session.canReadAgain)
        #expect(session.source(file: folder.appending(path: "missing.png")) == nil)
        #expect(session.errorMessage == "The file could not be opened.")
    }

    @Test func thePagesCanBeReadAgainAnotherWay() async throws {
        let (session, calls, _) = await make(replies: ["from the model"])
        session.use(.device)
        await session.load(.images([photo()], name: "Scan"))
        #expect(session.markdown == "device text")
        session.markdown = "edited"
        session.use(.model)
        await session.load(try #require(session.source))
        #expect(session.markdown == "from the model" && calls.pages.count == 1)
    }

    @Test func readTextStartsOnThisDeviceWithoutChangingTheSavedChoice() async {
        let (session, calls, defaults) = await make(replies: ["# From a model"])
        session.readOnDeviceThisVisit()
        #expect(session.reader == .device && session.plan == .device)
        #expect(defaults.string(forKey: PaperSession.readerKey) == nil, "the next visit from the Apps list still asks a model")
        await session.load(.images([photo()], name: "Photo"))
        #expect(session.markdown == "device text" && calls.pages.isEmpty, "the photo stayed on the device")
    }
}

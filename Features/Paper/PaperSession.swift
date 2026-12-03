import Foundation
import Observation
import UIKit

/// The state of one Paper screen: the pages that were scanned, how they are read, and the page as Markdown with LaTeX.
/// A page goes to a model only when `PaperLogic.plan` says so, and never to a cloud model before the one-time consent.
@MainActor @Observable
final class PaperSession {
    enum Phase: Equatable {
        case idle
        case reading(page: Int, of: Int)
    }

    /// The page, which the person can edit. Copy, Share and Send to Chat use it as it is now.
    var markdown = ""
    /// A read gave a page. Kept apart from `markdown`, so the page stays on screen while its text is edited to nothing.
    private(set) var hasPage = false
    private(set) var sourceName: String?
    /// The scanned pages, small, for the Photo view.
    private(set) var previews: [UIImage] = []
    private(set) var phase = Phase.idle
    var errorMessage: String?
    private(set) var note: String?
    private(set) var reader: PaperReader
    /// The last pages given, so they can be read again another way.
    private(set) var source: PaperSource?
    private var pickedID: String?
    private let picks: MiniAppModelPicks
    private let defaults: UserDefaults
    static let readerKey = "miniApps.paper.reader"

    var models: ModelStore?
    var deviceReader: any ImageTextReading = VisionTextReader()
    /// One page, as a JPEG, read by a model into Markdown.
    var askModel: @MainActor (Data, ModelDescriptor) async throws -> String = { _, _ in throw HeadlessError.noModel }
    /// The person agreed that cloud models get what is sent to them (Settings, Privacy).
    var cloudAccepted: @MainActor () -> Bool = { false }

    init(picks: MiniAppModelPicks = MiniAppModelPicks(), defaults: UserDefaults = .standard) {
        self.picks = picks
        self.defaults = defaults
        pickedID = picks.pick(for: PaperLogic.pickKey)
        reader = defaults.string(forKey: Self.readerKey).flatMap(PaperReader.init(rawValue:)) ?? .model
    }

    // MARK: What is on screen

    var isReading: Bool { phase != .idle }

    var canReadAgain: Bool { source != nil && !isReading }

    /// The person's pick, else the first model that reads images and can run now.
    var resolvedModel: ModelDescriptor? {
        guard let models else { return nil }
        return MiniAppModelChoice.choose([pickedID], from: models.listed(for: PaperLogic.requirement))
    }

    var plan: PaperPlan {
        PaperLogic.plan(reader: reader, model: resolvedModel, cloudAccepted: cloudAccepted())
    }

    // MARK: Choices

    func choose(_ model: ModelDescriptor) {
        pickedID = model.wireID
        picks.remember(model, for: PaperLogic.pickKey)
    }

    func use(_ reader: PaperReader) {
        self.reader = reader
        defaults.set(reader.rawValue, forKey: Self.readerKey)
    }

    /// "Read text" in the chat promises a read on this device, so this visit starts there. The saved choice stays.
    func readOnDeviceThisVisit() {
        reader = .device
    }

    // MARK: Pages

    /// The pages in a file from the Files importer, or nil with a message when it cannot be opened.
    func source(file url: URL) -> PaperSource? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            errorMessage = "The file could not be opened."
            return nil
        }
        let name = url.lastPathComponent
        return url.pathExtension.lowercased() == "pdf" ? .pdf(data, name: name) : .images([data], name: name)
    }

    func load(_ source: PaperSource) async {
        guard !isReading else { return }
        self.source = source
        markdown = ""
        hasPage = false
        errorMessage = nil
        note = nil
        previews = []
        phase = .reading(page: 1, of: 1)
        defer { phase = .idle }
        let plan = self.plan
        switch source {
        case .images(let images, let name):
            sourceName = name
            await read(images, plan: plan)
        case .pdf(let data, let name):
            sourceName = name
            // A model reads the page as a picture, because a PDF's text layer has lost its formulas.
            var usesModel = false
            if case .model = plan { usesModel = true }
            if !usesModel, let layer = TextExtraction.pdfText(data) {
                show(layer)
            } else {
                await read(await PDFPageImages.render(data, limit: PaperLogic.maxPages + 1), plan: plan)
            }
        }
    }

    private func read(_ images: [Data], plan: PaperPlan) async {
        let pages = PaperLogic.limited(images)
        note = PaperLogic.limitNote(total: images.count)
        previews = await PaperImages.previews(of: pages)
        var parts: [String] = []
        do {
            for (index, page) in pages.enumerated() {
                phase = .reading(page: index + 1, of: pages.count)
                if case .model(let model) = plan {
                    guard let jpeg = await PaperImages.jpeg(of: page) else { throw PaperError.unreadable }
                    if let text = PaperLogic.cleaned(try await askModel(jpeg, model)) { parts.append(text) }
                } else {
                    let read = try await deviceReader.read(page)
                    if !read.isEmpty { parts.append(read.rendered) }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        if parts.isEmpty {
            errorMessage = OCRLogic.noTextMessage
        } else {
            show(PaperLogic.join(parts))
        }
    }

    private func show(_ page: String) {
        markdown = page
        hasPage = true
    }
}

/// The page photos, shrunk off the main actor: a camera page is 12 megapixels.
enum PaperImages {
    @concurrent static func previews(of pages: [Data]) async -> [UIImage] {
        pages.compactMap { page in
            ImageProcessing.jpeg(from: page, maxSide: PaperLogic.previewSide).flatMap { UIImage(data: $0) }
        }
    }

    @concurrent static func jpeg(of page: Data) async -> Data? {
        ImageProcessing.jpeg(from: page, maxSide: PaperLogic.pageSide)
    }
}

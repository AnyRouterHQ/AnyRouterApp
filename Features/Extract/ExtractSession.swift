import Foundation
import Observation
import PDFKit
import UIKit

struct ExtractSeed: Equatable, Sendable {
    var data: Data
    var filename: String
    var isPDF: Bool
}

@MainActor @Observable
final class ExtractSession {
    enum Phase: Equatable { case idle, reading, extracting }

    private(set) var text = ""
    private(set) var sourceName: String?
    private(set) var fields: [ExtractedField] = []
    private(set) var phase = Phase.idle
    var errorMessage: String?
    private(set) var presetID = "receipt"
    private(set) var customFields: [FieldSpec] = []
    var usesCloudReader = false
    private(set) var selectedFieldID: String?
    private var pickedID: String?
    private let picks: MiniAppModelPicks
    static let pickKey = "extract"

    var models: ModelStore?
    var deviceReader: any ImageTextReading = VisionTextReader()
    var cloudReader: (String?) -> (any ImageTextReading)? = { _ in nil }
    var ask: @MainActor (String, String?) async throws -> String = { _, _ in throw HeadlessError.noModel }

    init(picks: MiniAppModelPicks = MiniAppModelPicks()) {
        self.picks = picks
        pickedID = picks.pick(for: Self.pickKey)
    }

    var preset: ExtractPreset { ExtractLogic.preset(id: presetID) ?? ExtractLogic.presets[0] }

    var activeFields: [FieldSpec] { preset.isCustom ? customFields : preset.fields }

    var lines: [DocumentLine] { ExtractLogic.lines(of: text) }

    /// Closing the screen would lose something. A sheet with it does not close by a swipe, and a notification asks first.
    var hasWork: Bool { phase != .idle || !text.isEmpty || !customFields.isEmpty }

    var canExtract: Bool { phase == .idle && ExtractLogic.canExtract(text: text, fields: activeFields) }

    var resolvedModel: ModelDescriptor? {
        guard let models else { return nil }
        return MiniAppModelChoice.choose(
            [pickedID, preset.preferredModel, preset.fallbackModel], from: models.listed(for: .chat))
    }

    func choose(_ model: ModelDescriptor) {
        pickedID = model.wireID
        picks.remember(model, for: Self.pickKey)
    }

    var cutNote: String? {
        guard let model = resolvedModel else { return nil }
        let limit = ExtractLogic.characterLimit(for: model.source)
        return text.count > limit ? ExtractLogic.cutNote(limit: limit, total: text.count) : nil
    }

    var sourceRanges: [Range<Int>] { fields.compactMap(\.source) }

    var selectedRange: Range<Int>? { fields.first { $0.id == selectedFieldID }?.source }

    func choosePreset(_ id: String) {
        guard id != presetID else { return }
        presetID = id
        clearAnswers()
    }

    func addCustomField(_ name: String) {
        customFields = ExtractLogic.adding(FieldSpec(name), to: customFields)
        clearAnswers()
    }

    /// Takes a field out. What it returns puts the field back in its place.
    func removeCustomField(_ name: String) -> (@MainActor () -> Void)? {
        guard let index = customFields.firstIndex(where: { $0.name == name }) else { return nil }
        let field = customFields.remove(at: index)
        clearAnswers()
        return {
            // The user may have typed the same name again since.
            guard !self.customFields.contains(where: { $0.name == name }) else { return }
            self.customFields.insert(field, at: min(index, self.customFields.count))
            // On another preset the answers on show do not come from these fields.
            if self.preset.isCustom { self.clearAnswers() }
        }
    }

    func setKind(_ kind: FieldSpec.Kind, ofCustomField name: String) {
        guard let index = customFields.firstIndex(where: { $0.name == name }) else { return }
        customFields[index].kind = kind
        clearAnswers()
    }

    func select(_ id: String) {
        let hasSource = fields.contains { $0.id == id && $0.source != nil }
        selectedFieldID = hasSource ? id : nil
    }

    private func clearAnswers() {
        fields = []
        selectedFieldID = nil
    }

    func load(_ seed: ExtractSeed) async {
        if seed.isPDF { await load(pdf: seed.data, name: seed.filename) } else { await load(images: [seed.data], name: seed.filename) }
    }

    func load(file url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            errorMessage = "The file could not be opened."
            return
        }
        await load(ExtractSeed(data: data, filename: url.lastPathComponent, isPDF: url.pathExtension.lowercased() == "pdf"))
    }

    func load(images: [Data], name: String) async {
        guard phase == .idle else { return }
        begin(name)
        defer { phase = .idle }
        await read(images, name: name)
    }

    func load(pdf data: Data, name: String) async {
        guard phase == .idle else { return }
        begin(name)
        defer { phase = .idle }
        if let layer = TextExtraction.pdfText(data) {
            text = layer
        } else {
            await read(await PDFPageImages.render(data), name: name)
        }
    }

    private func begin(_ name: String) {
        sourceName = name
        text = ""
        errorMessage = nil
        clearAnswers()
        phase = .reading
    }

    private func read(_ images: [Data], name: String) async {
        let cloud = usesCloudReader ? cloudReader(name) : nil
        var parts: [String] = []
        do {
            for image in images {
                let result: ImageText
                if let cloud {
                    // The server reads JPEG and PNG within 5 MiB; a camera's HEIC at full size is neither.
                    result = try await cloud.read(ImageProcessing.jpeg(from: image, maxSide: 3000) ?? image)
                } else {
                    result = try await deviceReader.read(image)
                }
                if !result.isEmpty { parts.append(result.rendered) }
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        text = OCRLogic.join(parts)
        if text.isEmpty { errorMessage = OCRLogic.noTextMessage }
    }

    func applyDemo(stage: String) {
        guard stage != "empty" else { return }
        sourceName = Self.demoName
        text = Self.demoText
        guard stage == "fields" || stage == "selected" else { return }
        fields = (try? ExtractLogic.parse(Self.demoReply, fields: activeFields, in: text)) ?? []
        if stage == "selected" { select("Total") }
    }

    func extract() async {
        guard canExtract else { return }
        guard let model = resolvedModel else {
            errorMessage = HeadlessError.noModel.message
            return
        }
        let requested = activeFields
        let limit = ExtractLogic.characterLimit(for: model.source)
        let service = ExtractService(ask: ask, characterLimit: { _ in limit })
        errorMessage = nil
        clearAnswers()
        phase = .extracting
        defer { phase = .idle }
        do {
            fields = try await service.extract(text: text, fields: requested, modelID: model.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

enum PDFPageImages {
    @concurrent static func render(_ pdf: Data, limit: Int = 6) async -> [Data] {
        guard let document = PDFDocument(data: pdf) else { return [] }
        return (0..<min(document.pageCount, limit)).compactMap { index in
            guard let page = document.page(at: index) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let scale = 2000 / max(bounds.width, bounds.height, 1)
            let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            return page.thumbnail(of: size, for: .mediaBox).pngData()
        }
    }
}

import Foundation
import UniformTypeIdentifiers

/// One page through a chat model that reads images: the page is the only attachment of one user message, under
/// `PaperLogic.prompt`. Engines load a photo from the attachment store, so the JPEG sits there for the length of the call
/// and is removed when it ends.
@MainActor
struct PaperModelReader {
    let registry: ModelRegistry
    var store = AttachmentStore.shared

    func read(_ jpeg: Data, model: ModelDescriptor) async throws -> String {
        let id = UUID()
        let path = try store.write(jpeg, id: id, fileExtension: "jpg")
        let page = ChatAttachment(
            id: id, kind: .image, filename: "page.jpg", utType: UTType.jpeg.identifier, byteCount: Int64(jpeg.count),
            relativePath: path)
        defer { store.remove(page) }
        var settings = GenerationParams()
        // A copy, not a draft: the same page should read the same way twice.
        settings.temperature = 0
        let message = ModelMessage(role: .user, content: PaperLogic.request, attachments: [page])
        let request = ModelRequest(prompt: ModelPrompt(system: PaperLogic.prompt, messages: [message]), settings: settings)
        var answer = ""
        for try await part in registry.model(for: model).stream(request) {
            if case .text(let piece) = part { answer += piece }
        }
        return answer
    }
}

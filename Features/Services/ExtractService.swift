import Foundation

@MainActor
struct ExtractService {
    var ask: @MainActor (String, String?) async throws -> String
    var characterLimit: @MainActor (String?) -> Int

    func extract(text: String, fields: [FieldSpec], modelID: String? = nil) async throws -> [ExtractedField] {
        guard ExtractLogic.canExtract(text: text, fields: fields) else { throw ExtractError.noText }
        let sent = ExtractLogic.clipped(text, limit: characterLimit(modelID)).text
        let reply = try await ask(ExtractLogic.prompt(fields: fields, text: sent), modelID)
        return try ExtractLogic.parse(reply, fields: fields, in: text)
    }

    static func make(chat: HeadlessChat) -> ExtractService {
        ExtractService(
            ask: { try await chat.ask($0, modelID: $1) },
            characterLimit: { id in
                let model = id.flatMap { id in chat.models.models.first { $0.id == id } } ?? chat.models.selected
                return ExtractLogic.characterLimit(for: model?.source ?? .apple)
            })
    }
}

import Foundation

/// What a catalog entry is for. The chat picker only ever shows `.chat`; an entry no rule recognises is `.other` and
/// is never listed.
enum ModelKind: String, Codable, Sendable, CaseIterable {
    case chat, embedding, rerank, decision, image, speech, transcription, other

    /// Order matters. Decision models look like text models (`category: "text"`), so they are told apart first, by the
    /// `systemone` capability or the `questions` parameter. Then the specific outputs (embeddings, scores, images,
    /// audio), then the `image` and `audio` categories, and only then text. An entry with no metadata at all is chat.
    static func classify(
        category: String?,
        inputModalities: [String],
        outputModalities: [String],
        capabilities: [String],
        supportedParameters: [String]
    ) -> ModelKind {
        if capabilities.contains("systemone") || supportedParameters.contains("questions") { return .decision }
        if category == "embedding" || outputModalities.contains("embeddings") { return .embedding }
        if category == "rerank" || outputModalities.contains("scores") { return .rerank }
        if outputModalities.contains("image") { return .image }
        if outputModalities.contains("audio") { return .speech }
        if category == "image" { return .image }
        if category == "audio" {
            return inputModalities.contains("audio") && outputModalities.contains("text") ? .transcription : .speech
        }
        if outputModalities.contains("text") { return .chat }
        if outputModalities.isEmpty, [nil, "text", "multimodal"].contains(category) { return .chat }
        return .other
    }
}

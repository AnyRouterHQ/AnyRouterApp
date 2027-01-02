import Foundation

enum ModelShortLabel {
    static let maxLength = 14

    private static let makers: Set<String> = ["google", "openai", "anthropic", "meta", "nvidia", "microsoft"]

    /// The name a model goes by everywhere: picker rows, the chat header, reply footers, switch notes, On-Device Models.
    /// An on-device model drops the quantization its catalog name carries in brackets ("Gemma 4 E2B (Q4_0 (QAT))" is
    /// "Gemma 4 E2B"); the auto router is "AnyRouter"; every other model keeps its name.
    static func name(of model: ModelDescriptor) -> String {
        if model.id == ModelDescriptor.autoRouterID { return "AnyRouter" }
        guard model.source == .gguf || model.source == .mlx, let bracket = model.displayName.range(of: " (") else {
            return model.displayName
        }
        return String(model.displayName[..<bracket.lowerBound])
    }

    /// An on-device model's variant for the second line of its row: the bracket of its catalog name without the
    /// nested brackets ("Q4_0 QAT"), else the format read from its file ("GGUF Q4_K_M", "MLX 4-bit"). Nil otherwise.
    static func variant(of model: ModelDescriptor) -> String? {
        guard model.source == .gguf || model.source == .mlx else { return nil }
        if let bracket = model.displayName.range(of: " (") {
            let inner = String(model.displayName[bracket.upperBound...].filter { $0 != "(" && $0 != ")" })
            let text = inner.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text }
        }
        return PickerRow.format(model)
    }

    /// The model of the chat, in the pill at the top.
    static func pill(_ model: ModelDescriptor) -> String {
        model.id == ModelDescriptor.autoRouterID ? String(localized: "Auto") : make(name(of: model))
    }

    static func make(_ name: String) -> String {
        var text = name
        if let bracket = text.range(of: " (") { text = String(text[..<bracket.lowerBound]) }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.first?.lowercased() == "apple" { return name.hasSuffix("(Cloud)") ? "Apple Cloud" : "Apple" }
        if words.count > 1, words[0].hasSuffix(":") { words.removeFirst() }
        if words.count > 1, makers.contains(words[0].lowercased()) { words.removeFirst() }
        if words.count > 1, words[0].lowercased() == "claude" { words.removeFirst() }
        while words.count > 2, words.joined(separator: " ").count > maxLength { words.removeLast() }
        return words.joined(separator: " ")
    }
}

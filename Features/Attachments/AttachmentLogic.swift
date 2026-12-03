import Foundation
import UniformTypeIdentifiers

enum AttachmentLogic {
    static let maxPerMessage = 10
    /// Largest file read from the Files importer. It is loaded whole, so a bigger one could end the app.
    static let maxFileBytes: Int64 = 50_000_000
    static let maxImageSide = 2048
    static let visionNote = "This model cannot see images. The text in them is sent instead."
    static let switchToVisionTitle = "Switch to a vision model"

    static var importableTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText, .commaSeparatedText, .json, .sourceCode, .xml, .image]
        if let markdown = UTType("net.daringfireball.markdown") { types.append(markdown) }
        return types
    }

    static func kind(forUTType identifier: String) -> ChatAttachment.Kind? {
        guard let type = UTType(identifier) else { return nil }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .text) || type.conforms(to: .json) || type.conforms(to: .xml) { return .text }
        return nil
    }

    /// Extensions read as text when the system does not know their type (Markdown on some systems, odd source files).
    static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "csv", "tsv", "json", "xml", "yaml", "yml", "toml", "log", "ini",
        "swift", "py", "js", "ts", "tsx", "jsx", "java", "kt", "c", "h", "cpp", "m", "mm", "go", "rs", "rb", "php",
        "sh", "sql", "html", "css", "tex",
    ]

    static func kind(forUTType identifier: String?, fileExtension: String) -> ChatAttachment.Kind? {
        if let identifier, let kind = kind(forUTType: identifier) { return kind }
        return textExtensions.contains(fileExtension.lowercased()) ? .text : nil
    }

    static func systemImage(for kind: ChatAttachment.Kind) -> String {
        switch kind {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .text: "doc.text"
        case .audio: "waveform"
        }
    }

    static func kindLabel(_ kind: ChatAttachment.Kind) -> String {
        switch kind {
        case .image: String(localized: "Photo")
        case .pdf: String(localized: "Document")
        case .text: String(localized: "Text")
        case .audio: String(localized: "Audio")
        }
    }

    static func subtitle(for attachment: ChatAttachment) -> String {
        var parts = [kindLabel(attachment.kind)]
        let fileExtension = (attachment.filename as NSString).pathExtension.uppercased()
        if !fileExtension.isEmpty { parts.append(fileExtension) }
        parts.append(sizeText(attachment.byteCount))
        return parts.joined(separator: " · ")
    }

    static func sizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static func capped(_ text: String) -> (text: String, truncated: Bool) {
        guard text.count > AttachmentPrompt.maxCharacters else { return (text, false) }
        return (String(text.prefix(AttachmentPrompt.maxCharacters)), true)
    }

    static func fittedSize(width: Int, height: Int, maxSide: Int = maxImageSide) -> (width: Int, height: Int) {
        let longest = max(width, height)
        guard longest > maxSide, longest > 0 else { return (width, height) }
        let scale = Double(maxSide) / Double(longest)
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    static func displayName(_ name: String, fallback: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).last?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return cleaned.isEmpty ? fallback : cleaned
    }

    static func hasImage(_ attachments: [ChatAttachment]) -> Bool { attachments.contains { $0.kind == .image } }

    static func note(for attachments: [ChatAttachment], model: ModelDescriptor?, alternative: ModelDescriptor? = nil) -> String? {
        guard hasImage(attachments), let model, !model.supportsVision else { return nil }
        guard let alternative else { return visionNote }
        return "\(visionNote) Try \(alternative.displayName)."
    }

    static func visionAlternative(in models: [ModelDescriptor]) -> ModelDescriptor? {
        models.first { $0.isInstalled && $0.supportsVision }
    }
}

extension ModelDescriptor {
    var supportsVision: Bool { capabilities.contains(.vision) || cloud?.supportsVision == true }
}

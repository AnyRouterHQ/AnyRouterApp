import Foundation

struct MentionItem: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case plugin(sourceID: String)
        case file(attachmentID: UUID, filename: String)
        case preset(presetID: String)
        /// A bot of the channel, with its stored face.
        case bot(id: String, face: String?)
        case command(SlashCommand)
    }

    var kind: Kind
    var title: String
    var trailing: String
    var icon: ToolSource.Icon
    var isOn: Bool? = nil
    var unavailableReason: String? = nil

    var isAvailable: Bool { unavailableReason == nil }

    var detail: String {
        if let unavailableReason { return unavailableReason }
        guard let isOn else { return trailing }
        return "\(trailing) · \(isOn ? "On" : "Off")"
    }

    var id: String {
        switch kind {
        case .plugin(let sourceID): "plugin/\(sourceID)"
        case .file(let attachmentID, _): "file/\(attachmentID.uuidString)"
        case .preset(let presetID): "preset/\(presetID)"
        case .bot(let id, _): "bot/\(id)"
        case .command(let command): "command/\(command.rawValue)"
        }
    }

    var forcedSourceID: String? {
        switch kind {
        case .plugin(let sourceID): sourceID
        case .file: ToolSourceCatalog.device.id
        case .preset, .bot, .command: nil
        }
    }

    var botID: String? { if case .bot(let id, _) = kind { id } else { nil } }
}

enum ComposerMention {
    static let prompt = "Type to search plugins, presets and files"
    static let pluginLabel = "Plugin"
    static let presetLabel = "Preset"
    static let fileLabel = "File"
    static let maxFiles = 8
    static let botPrompt = "Choose who answers"
    static let noToolsReason = "This model has no tools"

    static func query(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at != text.startIndex, !text[text.index(before: at)].isWhitespace { return nil }
        let rest = text[text.index(after: at)...]
        guard !rest.contains(where: \.isWhitespace) else { return nil }
        return String(rest)
    }

    static func items(
        sources: [ToolSource], files: [ChatAttachment], presets: [PromptPreset] = [],
        isOn: ((ToolSource) -> Bool)? = nil, unavailableReason: String? = nil
    ) -> [MentionItem] {
        let plugins = sources.map {
            MentionItem(
                kind: .plugin(sourceID: $0.id), title: $0.title, trailing: pluginLabel, icon: $0.icon,
                isOn: isOn?($0), unavailableReason: unavailableReason)
        }
        let helpers = presets.filter(\.hasOptions).map {
            MentionItem(kind: .preset(presetID: $0.id), title: $0.title, trailing: presetLabel, icon: .symbol($0.symbol))
        }
        let recent = files.suffix(maxFiles).reversed().map {
            MentionItem(
                kind: .file(attachmentID: $0.id, filename: $0.filename), title: $0.filename, trailing: fileLabel,
                icon: .symbol(symbol(for: $0.kind)), unavailableReason: unavailableReason)
        }
        return plugins + helpers + recent
    }

    private static func symbol(for kind: ChatAttachment.Kind) -> String {
        switch kind {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .text: "doc.text"
        case .audio: "waveform"
        }
    }

    static func filter(_ items: [MentionItem], query: String) -> [MentionItem] {
        let wanted = fold(query)
        guard !wanted.isEmpty else { return items }
        var starts: [MentionItem] = []
        var contains: [MentionItem] = []
        for item in items {
            let title = fold(item.title)
            if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(wanted) }) {
                starts.append(item)
            } else if title.contains(wanted) {
                contains.append(item)
            }
        }
        return starts + contains
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    static func removingQuery(from text: String) -> String {
        guard query(in: text) != nil, let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]).trimmingCharacters(in: .whitespaces)
    }

    static func forcedSourceIDs(of mentions: [MentionItem]) -> Set<String> {
        Set(mentions.compactMap(\.forcedSourceID))
    }

    static func hint(for mentions: [MentionItem]) -> String? {
        let plugins = mentions.compactMap { item -> String? in
            if case .plugin = item.kind { return item.title }
            return nil
        }
        let files = mentions.compactMap { item -> String? in
            if case .file(_, let name) = item.kind { return name }
            return nil
        }
        var sentences: [String] = []
        if !plugins.isEmpty { sentences.append("Use the tools of \(plugins.joined(separator: " and ")) to answer this message.") }
        let quoted = files.map { "\"" + $0 + "\"" }.joined(separator: " and ")
        if !files.isEmpty { sentences.append("Read " + quoted + " with the read_attachment tool first.") }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }}

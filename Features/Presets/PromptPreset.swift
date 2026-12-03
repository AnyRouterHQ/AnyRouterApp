import Foundation

struct PromptPreset: Identifiable, Codable, Hashable, Sendable {
    enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
        case learn, write, plan, code, explore
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var id: String
    var title: String
    var prompt: String
    var category: Category
    var symbol: String
    var options: [PresetOption]? = nil
    var offerOnPaste = false
    /// What the chip does instead of filling the composer (read a photo, use the clipboard, go offline). The prompt is
    /// empty for these.
    var action: PresetAction? = nil
    var onDevice = false
    var detail = ""
    var skill: String? = nil
    var task = false

    private enum CodingKeys: String, CodingKey {
        case id, title, prompt, category, symbol, options, offerOnPaste, action, onDevice, detail, skill, task
    }

    var cardDetail: String {
        if !detail.isEmpty { return detail }
        return action?.summary ?? prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }
}

enum PresetAction: String, Codable, CaseIterable, Sendable {
    case readPhoto
    case askClipboard
    case summarizeLink
    case goOffline
    case askPhoto

    var summary: String {
        switch self {
        case .readPhoto: "Reads the text in a photo on this device"
        case .askClipboard: "Ask about the text you copied"
        case .summarizeLink: "Summarize the page behind a copied link"
        case .goOffline: "Answer without internet, with a model on this device"
        case .askPhoto: "Pick a photo and ask about it"
        }
    }
}

struct PresetOption: Codable, Hashable, Identifiable, Sendable {
    struct Choice: Codable, Hashable, Identifiable, Sendable {
        var id: String
        var title: String
        var wording: String
    }

    var id: String
    var title: String
    var choices: [Choice]
}

extension PromptPreset {
    /// A preset saved before `offerOnPaste` existed still loads: the missing key means off. A decode error here would
    /// make the store set the user's whole presets file aside.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        prompt = try container.decode(String.self, forKey: .prompt)
        category = try container.decode(Category.self, forKey: .category)
        symbol = try container.decode(String.self, forKey: .symbol)
        options = try container.decodeIfPresent([PresetOption].self, forKey: .options)
        offerOnPaste = try container.decodeIfPresent(Bool.self, forKey: .offerOnPaste) ?? false
        action = try container.decodeIfPresent(PresetAction.self, forKey: .action)
        onDevice = try container.decodeIfPresent(Bool.self, forKey: .onDevice) ?? false
        detail = try container.decodeIfPresent(String.self, forKey: .detail) ?? ""
        skill = try container.decodeIfPresent(String.self, forKey: .skill)
        task = try container.decodeIfPresent(Bool.self, forKey: .task) ?? false
    }
}

enum PresetLogic {
    static func filter(_ items: [PromptPreset], category: PromptPreset.Category?, query: String = "") -> [PromptPreset] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            (category == nil || item.category == category)
                && (needle.isEmpty
                    || item.title.localizedCaseInsensitiveContains(needle)
                    || item.prompt.localizedCaseInsensitiveContains(needle))
        }
    }
}

import Foundation

/// A starter question or task the user can drop into the composer.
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
    /// SF Symbol name.
    var symbol: String
    /// Pickers the user fills in before the preset runs ("Tone", "Language"). The prompt names each one as `{id}`.
    var options: [PresetOption]? = nil
    /// Offered as a button above the keyboard when text is pasted into the message. Built-ins can be switched in Settings
    /// (see `PresetStore.offersOnPaste`); this is their default.
    var offerOnPaste = false
    /// What the chip does instead of filling the composer (read a photo, use the clipboard, go offline). The prompt is
    /// empty for these.
    var action: PresetAction? = nil
    /// A phone use case: listed first, and under "On this device" in the More menu.
    var onDevice = false
    /// The second line of a starter card, which reads on from the title ("Quiz me" / "on world geography").
    var detail = ""
    /// The name of a bundled skill whose steps go with this preset's message, on every model source (see `SkillPickLogic.preset`).
    var skill: String? = nil
    /// A starter for Task mode (tools on): shown on an empty chat only when the switch says Task and the model has tools.
    var task = false

    private enum CodingKeys: String, CodingKey {
        case id, title, prompt, category, symbol, options, offerOnPaste, action, onDevice, detail, skill, task
    }

    /// The card's second line. A preset without one, such as the person's own, shows what it does or its prompt.
    var cardDetail: String {
        if !detail.isEmpty { return detail }
        return action?.summary ?? prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }
}

/// A preset that runs something of the phone rather than writing a prompt.
enum PresetAction: String, Codable, CaseIterable, Sendable {
    /// Opens the photo picker and reads the text in the photo on the device.
    case readPhoto
    /// Puts the copied text in the composer, ready for a question about it.
    case askClipboard
    /// Summarizes the page behind a copied link.
    case summarizeLink
    /// Switches to a model that runs on the device, or offers the smallest one that fits.
    case goOffline
    /// Opens the photo picker and attaches the photo, for a model that sees it.
    case askPhoto

    /// The line under the title in lists.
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

/// One picker of a preset and the words each choice puts into the prompt. The first choice is the default.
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

/// Pure list logic for the presets UI, kept apart from views so it is testable.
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

import Foundation

/// What the user can ask for in a chat. The raw value is the key that a model writes and that a reply keeps.
enum AppSetting: String, Codable, CaseIterable, Sendable {
    case theme
    case textSize = "text_size"
    case replyFont = "reply_font"
    case readAloud = "read_aloud"
    case responseDetails = "response_details"
    case chatModel = "chat_model"
    // No row for "Thinking" while no engine reads that switch (PLAN.md F17): a reply must not say it changed something.
    case chatTools = "chat_tools"
    case compactChat = "compact_chat"
    case pauseBot = "pause_bot"
    // The app only opens the page of these.
    case cloudMessages = "cloud_messages"
    case diagnostics = "share_diagnostics"
    case account
    case keys = "api_keys"
    case toolServers = "tool_servers"
    case approvals
    case deleteBot = "delete_bot"
    case botLimits = "bot_limits"
    case deleteChats = "delete_chats"
    case deleteMemories = "delete_memories"
    case deleteModels = "delete_models"
    case modelCatalog = "model_catalog"
    case permissions = "ios_permissions"
}

/// A page that a reply can offer to open.
enum AppScreen: String, Codable, CaseIterable, Sendable {
    case account, responses, theme, presets, memory, skills, integrations
    case chatBehavior = "chat_behavior"
    case privacy, shortcuts, about
    case localModels = "local_models"
    case cloudModels = "anyrouter_models"
    case chatModel = "model_of_this_chat"
    case bots
    case bot
    case iosSettings = "ios_settings"
}

/// One value a setting can take.
struct AppSettingOption: Codable, Hashable, Sendable {
    enum Place: String, Codable, Sendable { case device, apple, anyRouter }

    /// What is stored and compared: a name from the table, or the id of a model.
    var value: String
    var title: String
    /// Where a model runs.
    var place = Place.device
    /// Prices for one million tokens, as text. Nil when the catalog does not say.
    var inputPrice: String?
    var outputPrice: String?
}

/// A change that a reply made or asked about, for its card and for Undo.
struct AppChangeRecord: Codable, Equatable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case done, undone, declined }

    var id = UUID()
    var setting: AppSetting
    /// The bot it is about: its id and its name at that time.
    var bot: AppSettingOption?
    /// Nil for an action, which has nothing to go back to.
    var old: AppSettingOption?
    var new: AppSettingOption
    var state: State
}

/// A page that a reply offers, because only the user changes what is there.
struct AppPageRow: Codable, Equatable, Identifiable, Sendable {
    var screen: AppScreen
    /// What the user asked for on that page. Nil when they asked for the page itself.
    var setting: AppSetting?
    var bot: AppSettingOption?

    var id: String { [screen.rawValue, setting?.rawValue, bot?.value].compactMap(\.self).joined(separator: "/") }
}

struct AppControlTrace: Codable, Equatable, Sendable {
    var changes: [AppChangeRecord] = []
    var pages: [AppPageRow] = []

    var isEmpty: Bool { changes.isEmpty && pages.isEmpty }
}

/// Who wrote a message of the user. A message without it was saved before the app kept it, and counts as `mixed`.
enum MessageAuthorship: String, Codable, Sendable {
    /// The user typed it here.
    case typed
    /// It holds, or may hold, text from somewhere else.
    case mixed
    /// Nobody sent it by hand: a schedule, a Shortcut, a link.
    case automatic

    static let pasteLength = 24

    /// Whether so much new text came at once that nobody typed it, also when it takes the place of older text. Code points
    /// count, not letters: one letter on the screen can carry a long text that nobody sees.
    static func isPaste(from old: String, to new: String) -> Bool {
        let before = Array(old.unicodeScalars), after = Array(new.unicodeScalars)
        guard after.count >= pasteLength else { return false }
        let shorter = min(before.count, after.count)
        var head = 0
        while head < shorter, before[head] == after[head] { head += 1 }
        var tail = 0
        while tail < shorter - head, before[before.count - 1 - tail] == after[after.count - 1 - tail] { tail += 1 }
        return after.count - head - tail >= pasteLength
    }
}

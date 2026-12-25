import Foundation

enum AppChangeLevel: Equatable, Sendable {
    /// Done at once, with Undo in the reply.
    case direct
    /// A card asks first.
    case confirm
    /// The app opens the page, and the user does it there.
    case byHand
}

extension AppSetting {
    /// The rules of the whole feature. More access, a cost and more data sent out always ask. A setting that is `byHand`
    /// has no value that a model could write.
    func level(for new: AppSettingOption?, inBotChat: Bool) -> AppChangeLevel {
        switch self {
        case .theme, .textSize, .replyFont, .readAloud, .responseDetails, .compactChat, .pauseBot: .direct
        case .chatModel: new?.place == .device ? .direct : .confirm
        // A bot must not get more tools through its own chat.
        case .chatTools: new?.value == AppSettingLogic.off.value ? .direct : inBotChat ? .byHand : .confirm
        case .cloudMessages, .diagnostics, .account, .keys, .toolServers, .approvals, .deleteBot, .botLimits, .deleteChats,
            .deleteMemories, .deleteModels, .modelCatalog, .permissions: .byHand
        }
    }

    var isByHand: Bool { level(for: AppSettingLogic.off, inBotChat: false) == .byHand }

    var title: String {
        switch self {
        case .theme: "Theme"
        case .textSize: "Text size"
        case .replyFont: "Reply font"
        case .readAloud: "Read replies aloud"
        case .responseDetails: "Response details"
        case .chatModel: "Model of this chat"
        case .chatTools: "Mode of this chat"
        case .compactChat: "Compact this conversation"
        case .pauseBot: "Pause a bot"
        case .cloudMessages: "Send messages to cloud models"
        case .diagnostics: "Share anonymous diagnostics"
        case .account: "Account and credit"
        case .keys: "API keys"
        case .toolServers: "Tool servers"
        case .approvals: "What asks before it runs"
        case .deleteBot: "Delete a bot"
        case .botLimits: "Tools and limits of a bot"
        case .deleteChats: "Delete conversations"
        case .deleteMemories: "Delete memories"
        case .deleteModels: "Delete models"
        case .modelCatalog: "Model catalog"
        case .permissions: "Permissions"
        }
    }

    /// Where the user finds it.
    var screen: AppScreen {
        switch self {
        case .theme: .theme
        case .textSize, .replyFont, .responseDetails: .responses
        case .readAloud, .modelCatalog, .deleteModels: .localModels
        case .chatModel, .chatTools, .compactChat: .chatModel
        case .pauseBot, .deleteBot, .botLimits: .bot
        case .cloudMessages, .diagnostics, .deleteChats: .privacy
        case .account, .keys: .account
        case .toolServers, .approvals: .integrations
        case .deleteMemories: .memory
        case .permissions: .iosSettings
        }
    }

    /// The switches of a chat stand in the chat itself.
    var hasPage: Bool { ![.chatTools, .compactChat].contains(self) }

    /// Words in a question that point at the setting, for models that are too small for the whole list. English and
    /// Vietnamese, whole words only.
    var phrases: [String] {
        switch self {
        case .theme: ["dark mode", "light mode", "dark theme", "light theme", "theme", "giao diện", "chế độ tối", "chế độ sáng", "nền tối", "nền sáng"]
        case .textSize: ["text size", "font size", "bigger text", "larger text", "smaller text", "text bigger", "text larger", "text smaller",
                         "cỡ chữ", "chữ to", "chữ nhỏ", "chữ lớn"]
        case .replyFont: ["font", "serif", "rounded letters", "phông chữ", "kiểu chữ"]
        case .readAloud: ["aloud", "out loud", "đọc to", "đọc thành tiếng", "đọc câu trả lời"]
        case .responseDetails: ["response details", "reply details", "chi tiết câu trả lời", "chi tiết trả lời"]
        case .chatModel: ["another model", "different model", "cheaper model", "smaller model", "bigger model", "faster model", "better model",
                          "switch model", "switch the model", "change model", "change the model", "mô hình khác", "mô hình rẻ", "mô hình nhỏ",
                          "đổi mô hình"]
        case .chatTools: ["tools on", "tools off", "turn on tools", "turn off tools", "turn on the tools", "turn off the tools", "without tools",
                          "task mode", "chat mode", "bật công cụ", "tắt công cụ"]
        case .compactChat: ["compact this", "compact the", "compact now", "shorten this chat", "shorten the chat", "shorten this conversation",
                            "shorten the conversation", "rút gọn cuộc", "rút gọn đoạn"]
        case .pauseBot: ["pause", "tạm dừng"]
        case .cloudMessages: ["cloud models", "to the cloud", "đám mây"]
        case .diagnostics: ["diagnostics", "crash reports", "chẩn đoán"]
        case .account: ["sign in", "sign out", "log in", "log out", "my account", "buy credit", "add credit", "my credit",
                        "đăng nhập", "đăng xuất", "tài khoản", "nạp tiền"]
        case .keys: ["api key", "api keys", "access token", "khóa api"]
        case .toolServers: ["tool server", "tool servers", "mcp"]
        case .approvals: ["stop asking", "without asking", "always allow", "đừng hỏi", "không cần hỏi"]
        case .deleteBot: ["delete bot", "delete the bot", "delete this bot", "delete my bot", "xóa bot"]
        case .botLimits: ["runs a day", "more runs", "số lần chạy"]
        case .deleteChats: ["delete all chats", "delete all conversations", "delete my chats", "clear my history", "xóa hết"]
        case .deleteMemories: ["delete my memories", "delete all memories", "forget everything", "xóa trí nhớ"]
        case .deleteModels: ["delete the model", "delete a model", "delete my models", "xóa mô hình"]
        case .modelCatalog: ["model catalog", "danh mục mô hình"]
        case .permissions: ["microphone access", "camera access", "photo access", "ios settings"]
        }
    }
}

extension AppScreen {
    /// Nil for a page outside Settings, and for the first page of Settings, which shows the account.
    var destination: SettingsDestination? {
        switch self {
        case .responses: .responseCustomization
        case .theme: .theme
        case .presets: .presets
        case .memory: .memory
        case .skills: .skills
        case .integrations: .integrations
        case .chatBehavior: .chatBehavior
        case .privacy: .privacy
        case .shortcuts: .shortcuts
        case .about: .about
        case .localModels: .localModels
        case .cloudModels: .anyRouterModels
        case .account, .chatModel, .bots, .bot, .iosSettings: nil
        }
    }

    var title: String {
        if let destination { return destination.title }
        return switch self {
        case .chatModel: "Choose Model"
        case .bots: "Bots"
        case .bot: "Bot"
        case .iosSettings: "iOS Settings"
        default: "Settings"
        }
    }

    var symbol: String {
        if let destination { return destination.systemImage }
        return switch self {
        case .chatModel: "cpu"
        case .bots, .bot: RootTab.bots.systemImage
        case .iosSettings: "gear"
        default: "person.crop.circle"
        }
    }

    /// Those that a model may name. The page of a bot needs the name of the bot, which `edit_bot` takes.
    static var named: [AppScreen] { allCases.filter { $0 != .bot } }
}

enum AppSettingLogic {
    static let on = AppSettingOption(value: "on", title: "On")
    static let off = AppSettingOption(value: "off", title: "Off")
    static let onOff = [on, off]
    /// The mode of a chat is its one switch for all tools. A single tool is on or off for the whole app, so no row changes it.
    static let task = AppSettingOption(value: on.value, title: ChatModeLogic.title(isTask: true))
    static let chat = AppSettingOption(value: off.value, title: ChatModeLogic.title(isTask: false))
    static let now = AppSettingOption(value: "now", title: "Now")
    static let active = AppSettingOption(value: "active", title: "Active")
    static let paused = AppSettingOption(value: "paused", title: "Paused")

    static func isOn(_ value: Bool) -> AppSettingOption { value ? on : off }

    /// One for each step of `ReplyText.steps`, the smallest first.
    static let textSizes = [
        AppSettingOption(value: "smallest", title: "Smallest"), AppSettingOption(value: "small", title: "Small"),
        AppSettingOption(value: "default", title: "Default"), AppSettingOption(value: "large", title: "Large"),
        AppSettingOption(value: "extra_large", title: "Extra Large"), AppSettingOption(value: "largest", title: "Largest"),
    ]

    static func textSize(step: Int) -> AppSettingOption { textSizes[ReplyText.clamped(step) - ReplyText.steps.lowerBound] }

    static func textStep(_ value: String) -> Int? {
        textSizes.firstIndex { $0.value == value }.map { $0 + ReplyText.steps.lowerBound }
    }

    static func option(for model: ModelDescriptor) -> AppSettingOption {
        let pricing = model.cloud?.pricing
        let isFree = pricing?.isFree == true
        return AppSettingOption(
            value: model.id, title: ToolApprovalPrompt.plainName(model.displayName),
            place: model.source == .anyrouter ? .anyRouter : OfflineLogic.needsNetwork(model) ? .apple : .device,
            inputPrice: isFree ? "Free" : pricing?.input.map(PriceFormat.amount),
            outputPrice: isFree ? "Free" : pricing?.output.map(PriceFormat.amount))
    }

    /// The one option that the text names, by its value or else by its title. Nothing is guessed: a text that fits no
    /// option, or more than one, gives nil.
    static func parse(_ text: String, from options: [AppSettingOption]) -> AppSettingOption? {
        let asked = text.lowercased()
        if let match = options.first(where: { $0.value.lowercased() == asked }) { return match }
        let titled = options.filter { $0.title.lowercased() == asked }
        return titled.count == 1 ? titled[0] : nil
    }

    static let maxListed = 12

    /// The values for a model to read. A list that is too long is cut and says so.
    static func listing(_ options: [AppSettingOption], limit: Int = maxListed) -> String {
        let shown = options.prefix(limit).map(line).joined(separator: ", ")
        return options.count > limit ? shown + ", and \(options.count - limit) more" : shown
    }

    private static func line(_ option: AppSettingOption) -> String {
        guard option.value.contains("/") else { return option.value }
        guard let input = option.inputPrice, let output = option.outputPrice else { return "\(option.value) (\(option.title))" }
        return "\(option.value) (\(option.title), \(input == output ? input : "\(input) in, \(output) out"))"
    }

    /// The models of this device first, then by price, and those without a price last.
    static func byPrice(_ models: [ModelDescriptor]) -> [ModelDescriptor] {
        func rank(_ model: ModelDescriptor) -> (Int, Decimal) {
            guard OfflineLogic.needsNetwork(model) else { return (0, 0) }
            guard let pricing = model.cloud?.pricing else { return (2, 0) }
            if pricing.isFree { return (1, 0) }
            guard let output = pricing.output else { return (2, 0) }
            return (1, output)
        }
        return models.enumerated()
            .sorted { (rank($0.element).0, rank($0.element).1, $0.offset) < (rank($1.element).0, rank($1.element).1, $1.offset) }
            .map(\.element)
    }

    static let maxMatches = 5

    /// The settings that a question talks about, those with more of its words first.
    static func matches(in question: String) -> [AppSetting] {
        let words = padded(question)
        let found: [(AppSetting, Int)] = AppSetting.allCases.map { setting in
            (setting, setting.phrases.filter { words.contains(padded($0)) }.map(\.count).reduce(0, +))
        }
        // `allCases` keeps the order of two that fit as well.
        return found.enumerated().filter { $0.element.1 > 0 }
            .sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }
            .prefix(maxMatches).map(\.element.0)
    }

    private static func padded(_ text: String) -> String {
        let words = text.precomposedStringWithCanonicalMapping.lowercased().split { !$0.isLetter && !$0.isNumber }
        return " " + words.joined(separator: " ") + " "
    }
}

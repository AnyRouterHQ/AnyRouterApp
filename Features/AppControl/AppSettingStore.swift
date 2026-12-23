import Foundation

/// Reads and writes the settings of the table where the app keeps them. It checks no rule: `AppControl` does, and the cards
/// are the user's own hand.
@MainActor
struct AppSettingStore {
    let chat: ChatViewModel
    let voice: VoiceSettings

    private var settings: AppSettings { chat.settings }

    func options(for setting: AppSetting) -> [AppSettingOption] {
        switch setting {
        case .theme: AppSettings.Appearance.allCases.map { AppSettingOption(value: $0.rawValue, title: $0.title) }
        case .textSize: AppSettingLogic.textSizes
        case .replyFont: ReplyFont.allCases.map { AppSettingOption(value: $0.rawValue, title: $0.title) }
        case .readAloud, .responseDetails: AppSettingLogic.onOff
        case .chatTools: [AppSettingLogic.task, AppSettingLogic.chat]
        case .chatModel: AppSettingLogic.byPrice(chatModels).map(AppSettingLogic.option)
        case .compactChat: [AppSettingLogic.now]
        case .pauseBot: [AppSettingLogic.active, AppSettingLogic.paused]
        default: []
        }
    }

    private var chatModels: [ModelDescriptor] {
        chat.models.models.filter { $0.isInstalled && $0.capabilities.contains(.chat) }
    }

    /// The bots that a reply may name.
    var bots: [AppSettingOption] {
        (chat.agents?.agents ?? []).map { AppSettingOption(value: $0.id, title: ToolApprovalPrompt.plainName($0.name)) }
    }

    /// Nil for an action, and for a bot or a model that is gone.
    func current(_ setting: AppSetting, bot: String? = nil) -> AppSettingOption? {
        switch setting {
        case .theme: return AppSettingOption(value: settings.appearance.rawValue, title: settings.appearance.title)
        case .textSize: return AppSettingLogic.textSize(step: settings.replyTextStep)
        case .replyFont: return AppSettingOption(value: settings.replyFont.rawValue, title: settings.replyFont.title)
        case .readAloud: return AppSettingLogic.isOn(voice.readRepliesAloud)
        case .responseDetails: return AppSettingLogic.isOn(settings.showResponseDetails)
        case .chatModel: return chat.model.map(AppSettingLogic.option)
        case .chatTools: return chat.toolsEnabled ? AppSettingLogic.task : AppSettingLogic.chat
        case .pauseBot:
            guard let bot, let agent = chat.agents?.agent(bot) else { return nil }
            return agent.status == .paused ? AppSettingLogic.paused : AppSettingLogic.active
        default: return nil
        }
    }

    /// Why the setting cannot change now, for the model to say.
    func obstacle(to setting: AppSetting) -> String? {
        switch setting {
        case .chatTools where !chat.supportsTools: "The model of this chat cannot use tools."
        case .compactChat where !chat.hasMessagesToFold: "This chat is too short to compact."
        default: nil
        }
    }

    /// Compacting is not done here: it starts when the reply that asked for it has ended.
    func set(_ setting: AppSetting, bot: String? = nil, to value: String) throws {
        switch setting {
        case .theme: if let theme = AppSettings.Appearance(rawValue: value) { settings.appearance = theme }
        case .textSize: if let step = AppSettingLogic.textStep(value) { settings.replyTextStep = step }
        case .replyFont: if let font = ReplyFont(rawValue: value) { settings.replyFont = font }
        case .readAloud: voice.readRepliesAloud = value == AppSettingLogic.on.value
        case .responseDetails: settings.showResponseDetails = value == AppSettingLogic.on.value
        case .chatModel:
            guard let model = chatModels.first(where: { $0.id == value }) else {
                throw BuiltInToolError("That model is not here any more.")
            }
            chat.choose(model)
        case .chatTools: chat.setToolsEnabled(value == AppSettingLogic.on.value)
        case .pauseBot:
            guard let bot, let agents = chat.agents else { return }
            if value == AppSettingLogic.paused.value { try agents.pause(bot) } else { try agents.resume(bot) }
        default: break
        }
    }

    // MARK: - The cards

    func current(_ record: AppChangeRecord) -> AppSettingOption? { current(record.setting, bot: record.bot?.value) }

    /// Puts the old value back, but only while the one that the reply set is still there.
    func undo(_ id: UUID, in reply: MessageRecord) {
        guard let index = reply.appControl.changes.firstIndex(where: { $0.id == id }) else { return }
        let record = reply.appControl.changes[index]
        guard AppChangeLogic.canUndo(record, current: current(record)), let old = record.old else { return }
        apply(old, at: index, in: reply, as: record.new)
    }

    /// The user moved the control on the card.
    func move(_ id: UUID, to option: AppSettingOption, in reply: MessageRecord) {
        guard let index = reply.appControl.changes.firstIndex(where: { $0.id == id }) else { return }
        apply(option, at: index, in: reply, as: option)
    }

    /// `kept` is what the record says the reply set.
    private func apply(_ option: AppSettingOption, at index: Int, in reply: MessageRecord, as kept: AppSettingOption) {
        let record = reply.appControl.changes[index]
        do {
            try set(record.setting, bot: record.bot?.value, to: option.value)
        } catch {
            return chat.showError(error.localizedDescription)
        }
        var moved = AppChangeLogic.moved(record, to: option)
        moved.new = kept
        reply.appControl.changes[index] = moved
        try? chat.save(chat.context)
    }
}

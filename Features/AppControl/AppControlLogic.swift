import Foundation

/// A part of the app that `read_app` tells about.
enum AppTopic: String, CaseIterable, Sendable {
    case look, replies, memory, tools, models, bots, voice
    case thisChat = "this_chat"

    /// The settings that the topic lists. What has no row here is not told.
    var settings: [AppSetting] {
        switch self {
        case .look: [.theme, .textSize, .replyFont]
        case .replies: [.responseDetails, .readAloud]
        case .memory: [.deleteMemories]
        case .tools: [.chatTools, .toolServers, .approvals]
        case .models: [.chatModel, .cloudMessages, .deleteModels, .modelCatalog]
        case .bots: [.botLimits, .deleteBot]
        case .voice: [.readAloud]
        case .thisChat: [.chatModel, .chatTools, .compactChat]
        }
    }
}

/// Changes the app for one reply, when the user asks for it. `ChatViewModel.appControl(for:)` makes it, and only for a message
/// the user sent in a chat on the screen. Each call is worked out from the table twice: before the card and before the change.
@MainActor
final class AppControl {
    /// A call as the table reads it, from whichever tool it came.
    struct Request: Sendable {
        /// What the model wrote, which tells one call from another.
        var arguments: JSONValue
        var key: String?
        var value: String?
    }

    private enum Plan {
        case change(AppChange, asks: Bool)
        case page(AppPageRow)
        case nothing(String)
    }

    static let maxChanges = 3
    static let maxPages = 3

    let store: AppSettingStore
    /// The keys of `change_app`.
    let keys: [AppSetting]
    private let reply: MessageRecord
    private let isMixed: @MainActor () -> Bool
    /// Set in a reply that goes on after it waited for the user: only the calls that waited may run, and they ask again.
    private let waiting: Set<JSONValue>?
    /// What the reply changed before this one took its place.
    private let earlier: [AppChangeRecord]
    /// The model of this reply reads text of others that the chat's record does not show, or not yet.
    private var readOutside = false
    /// The changes on the cards, by the call that asked.
    private var asked: [JSONValue: AppChange] = [:]

    init(store: AppSettingStore, keys: [AppSetting], reply: MessageRecord, waiting: Set<JSONValue>?, isMixed: @escaping @MainActor () -> Bool) {
        self.store = store
        self.keys = keys
        self.reply = reply
        self.waiting = waiting
        self.isMixed = isMixed
        earlier = waiting == nil ? reply.appControl.changes : []
    }

    private var bot: String? { store.chat.thread?.agentID }

    func noteCall(_ call: ToolCall, from source: String?) {
        if OutsideText.isRead(by: ToolStep(call: call, result: nil, sourceID: source)) { readOutside = true }
    }

    // MARK: - Changing

    /// The words for the card, nil for a change that needs none. Throws when the call cannot run at all.
    func note(for request: Request) throws -> String? {
        guard case .change(let change, asks: true) = try plan(request) else { return nil }
        asked[request.arguments] = change
        return AppChangeLogic.card(for: change).text
    }

    /// The change on the card of `call`.
    func change(askedBy call: ToolCall) -> AppChange? {
        MCPToolHost.arguments(from: call.argumentsJSON).flatMap { asked[$0] }
    }

    func declined(_ call: ToolCall) {
        guard let arguments = MCPToolHost.arguments(from: call.argumentsJSON), let change = asked.removeValue(forKey: arguments),
            !ChatViewModel.isGone(reply)
        else { return }
        note(change, .declined)
    }

    func run(_ request: Request) throws -> String {
        let allowed = asked.removeValue(forKey: request.arguments)
        switch try plan(request) {
        case .nothing(let text): return text
        case .page(let row): return offer(row)
        case .change(let change, let asks):
            // The user said yes to one exact change. Another one, or one that has to ask by now, needs its own card.
            if asks || allowed != nil, allowed != change { throw BuiltInToolError(Self.movedText) }
            try store.set(change.setting, bot: change.bot?.value, to: change.new.value)
            note(change, .done)
            guard let old = change.old else { return "It starts when your reply ends. Say so in one short sentence." }
            return "\(change.bot?.title ?? change.setting.title): was \(old.title), now \(change.new.title). "
                + "The user sees the change with Undo, so one short sentence is enough."
        }
    }

    static let movedText = "Not changed: something else changed while the question waited."
    static let onlyWaitingText = "Not changed. Ask the user to write it again."

    private func note(_ change: AppChange, _ state: AppChangeRecord.State) {
        reply.appControl.changes.append(
            AppChangeRecord(setting: change.setting, bot: change.bot, old: change.old, new: change.new, state: state))
        try? store.chat.save(store.chat.context)
    }

    private func plan(_ request: Request) throws -> Plan {
        if ChatViewModel.isGone(reply) { throw BuiltInToolError(Self.onlyWaitingText) }
        if let waiting, !waiting.contains(request.arguments) { throw BuiltInToolError(Self.onlyWaitingText) }
        guard let key = request.key, let setting = AppSetting(rawValue: key), setting == .pauseBot || keys.contains(setting) else {
            throw BuiltInToolError("Not changed. key is one of: \(keys.map(\.rawValue).joined(separator: ", ")).")
        }
        if setting.isByHand { return .page(AppPageRow(screen: page(of: setting), setting: setting, bot: ownBot(for: setting))) }
        let made = reply.appControl.changes
        if made.contains(where: { $0.state == .declined }) { throw BuiltInToolError("Not changed. The user said no, so change nothing else now.") }
        if made.count >= Self.maxChanges {
            throw BuiltInToolError("Not changed. A reply makes \(Self.maxChanges) changes at most. Ask the user to write again.")
        }
        let named = setting == .pauseBot ? try namedBot(request.value) : nil
        if let done = earlier.first(where: { $0.setting == setting && $0.bot?.value == named?.value }) {
            return .nothing("Already done for this message: \(AppChangeLogic.title(of: done)) is \(done.new.title).")
        }
        let old = store.current(setting, bot: named?.value)
        let new = setting == .pauseBot ? AppSettingLogic.paused : try value(request.value, of: setting, old: old)
        if let old, old.value == new.value { return .nothing("\(named?.title ?? setting.title) is \(old.title) already.") }
        if let obstacle = store.obstacle(to: setting) { return .nothing("Not changed. \(obstacle)") }
        if CloudConsentLogic.needsConsent(source: new.place == .anyRouter ? .anyrouter : nil, accepted: store.chat.settings.cloudSharingAccepted) {
            return .page(AppPageRow(screen: .privacy, setting: .cloudMessages))
        }
        let level = setting.level(for: new, inBotChat: bot != nil)
        if level == .byHand { return .page(AppPageRow(screen: .bot, setting: .botLimits, bot: ownBot(for: .botLimits))) }
        let change = AppChange(setting: setting, bot: named, old: old, new: new, isMixed: readOutside || isMixed())
        // Nobody sees the change while the chat is not on the screen, so it waits for the user there.
        return .change(change, asks: level == .confirm || change.isMixed || waiting != nil || store.chat.isAway)
    }

    private func value(_ text: String?, of setting: AppSetting, old: AppSettingOption?) throws -> AppSettingOption {
        let options = store.options(for: setting)
        if let text, let option = AppSettingLogic.parse(text, from: options) { return option }
        let isNow = old.map { " It is \($0.value) now." } ?? ""
        throw BuiltInToolError("Not changed. \(setting.rawValue) takes one of: \(AppSettingLogic.listing(options)).\(isNow)")
    }

    private func namedBot(_ name: String?) throws -> AppSettingOption {
        let bots = store.bots
        if let name, let match = AppSettingLogic.parse(name, from: bots) { return match }
        throw BuiltInToolError("No single bot has that name. The bots: \(Self.names(bots)).")
    }

    private static func names(_ bots: [AppSettingOption]) -> String {
        bots.isEmpty ? "none" : bots.prefix(AppSettingLogic.maxListed).map { "“\($0.title)”" }.joined(separator: ", ")
    }

    // MARK: - Pages

    /// The page of the bot whose chat this is, else the list of bots.
    private func page(of setting: AppSetting) -> AppScreen {
        setting.screen == .bot && ownBot(for: setting) == nil ? .bots : setting.screen
    }

    private func ownBot(for setting: AppSetting) -> AppSettingOption? {
        setting.screen == .bot ? store.bots.first { $0.value == bot } : nil
    }

    func openPage(of name: String?) throws -> String { offer(AppPageRow(screen: .bot, bot: try namedBot(name))) }

    func open(_ screen: String?) throws -> String {
        guard let screen, let page = AppScreen(rawValue: screen), AppScreen.named.contains(page) else {
            throw BuiltInToolError("screen is one of: \(AppScreen.named.map(\.rawValue).joined(separator: ", ")).")
        }
        return offer(AppPageRow(screen: page))
    }

    private func offer(_ row: AppPageRow) -> String {
        let pages = reply.appControl.pages
        if ChatViewModel.isGone(reply) || pages.count >= Self.maxPages && !pages.contains(row) { return "Say where it is: \(row.screen.title)." }
        if !pages.contains(row) { reply.appControl.pages.append(row) }
        let place = "The user now has a button that opens \(row.screen.title)."
        return row.setting == nil ? place : "Not changed. Only the user can do this, on that page. " + place
    }

    // MARK: - Reading

    /// Never a key, the account, an address of a server, a memory, a chat or instructions: only rows of the table.
    func read(_ topic: String?) throws -> String {
        guard let topic, let topic = AppTopic(rawValue: topic) else {
            throw BuiltInToolError("topic is one of: \(AppTopic.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        var lines = topic.settings.map { line(for: $0, limit: topic == .models ? 40 : AppSettingLogic.maxListed) }
        if topic == .bots {
            lines.insert(contentsOf: store.bots.prefix(20).map { bot in
                "“\(bot.title)”: \(store.current(.pauseBot, bot: bot.value) == AppSettingLogic.paused ? "paused" : "active")"
            }, at: 0)
        }
        return lines.joined(separator: "\n")
    }

    private func line(for setting: AppSetting, limit: Int) -> String {
        if setting.isByHand { return "\(setting.rawValue): only the user changes it, on the page \(setting.screen.title)." }
        let now = store.current(setting).map { "\($0.value) now; " } ?? ""
        return "\(setting.rawValue): \(now)takes \(AppSettingLogic.listing(store.options(for: setting), limit: limit))."
    }

    // MARK: - Tools

    /// The four tools for a cloud model, whose list stays the same in every chat. A small model gets one with the matching rows.
    func host(over base: any ToolHost, approver: AppChangeApprover?, isSmall: Bool) -> AppControlHost {
        // The model reads what a server of the user says about its tools, also when it calls none.
        if base.specs.contains(where: { !Self.isKnown(base.sourceID(forTool: $0.name)) }) { readOutside = true }
        let change = ChangeAppTool(control: self, keys: keys, details: isSmall ? smallDetails : AppControlTool.fullDetails)
        let tools: [any BuiltInTool] = isSmall
            ? [change] : [ReadAppTool(control: self), change, EditBotTool(control: self), OpenScreenTool(control: self)]
        // With `knowledge` the guard only looks at what leaves the device, which nothing here does.
        let own = AgentToolHost(
            builtIns: tools, search: nil, mcp: nil, approver: approver,
            exfiltration: ExfiltrationGuard(userTexts: [], knowledge: { AgentKnowledge() }))
        return AppControlHost(base: base, own: own, control: self)
    }

    private static func isKnown(_ source: String?) -> Bool {
        guard let source else { return false }
        return [ToolSourceCatalog.device.id, ToolSourceCatalog.anyRouter.id].contains(source) || ToolSourceCatalog.isCurated(serverID: source)
    }

    /// The matching rows with their values, so a small model needs no call to read them.
    private var smallDetails: String {
        keys.map { setting in
            if setting.isByHand { return "\(setting.rawValue): open." }
            if setting == .pauseBot { return "pause_bot: the name of the bot. \(Self.names(store.bots))." }
            return line(for: setting, limit: 6)
        }.joined(separator: " ")
    }
}

enum AppControlTool {
    static let change = "change_app"
    static let read = "read_app"
    static let bot = "edit_bot"
    static let open = "open_screen"
    static let names: Set<String> = [change, read, bot, open]

    static let fullDetails = [
        "theme: system, light, dark.",
        "text_size: \(AppSettingLogic.listing(AppSettingLogic.textSizes)).",
        "reply_font: system, serif, rounded.",
        "read_aloud, response_details, chat_tools (this chat): on, off.",
        "chat_model: an id from read_app with topic models; it changes this chat only.",
        "compact_chat: now.",
        "The other keys take the value open: only the user changes them, and the app shows a button to the page.",
    ].joined(separator: " ")

    /// A call that a card stands for, so the steps of the reply leave it out. One that failed stays there.
    static func isOwn(_ step: ToolStep) -> Bool {
        step.sourceID == ToolSourceCatalog.device.id && names.contains(step.call.name) && ToolRowLogic.status(of: step) != .failed
    }

    static func schema(_ properties: [(name: String, values: [String]?)]) -> JSONSchema {
        let fields = properties.map { property -> (String, JSONValue) in
            var field: [String: JSONValue] = ["type": .string("string")]
            if let values = property.values { field["enum"] = .array(values.map { .string($0) }) }
            return (property.name, .object(field))
        }
        return JSONSchema(.object([
            "type": .string("object"),
            "properties": .object(Dictionary(uniqueKeysWithValues: fields)),
            "required": .array(properties.map { .string($0.name) }),
        ]))
    }
}

/// Puts the app's own words on the card, and keeps a no.
struct AppChangeApprover: ToolApproving {
    let base: any ToolApproving
    let control: AppControl

    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        var shown = request
        shown.change = await control.change(askedBy: request.call)
        let decision = await base.decide(shown)
        // A question that is taken back, because the reply was stopped or its chat was left, was not answered.
        if decision == .deny, !Task.isCancelled { await control.declined(request.call) }
        return decision
    }
}

/// The tools of a chat with those that change the app beside them. Their names win over the same names from a tool server.
struct AppControlHost: ToolHost {
    let base: any ToolHost
    let own: AgentToolHost
    let control: AppControl

    private func isOwn(_ name: String) -> Bool { own.specs.contains { $0.name == name } }

    var specs: [ToolSpec] { base.specs.filter { !isOwn($0.name) } + own.specs }

    func execute(_ call: ToolCall) async -> ToolResult {
        if isOwn(call.name) { return await own.execute(call) }
        await control.noteCall(call, from: base.sourceID(forTool: call.name))
        return await base.execute(call)
    }

    func sourceID(forTool name: String) -> String? { isOwn(name) ? own.sourceID(forTool: name) : base.sourceID(forTool: name) }
}

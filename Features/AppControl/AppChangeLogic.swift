import Foundation

/// One exact change that the app worked out from its own table. A model only named the setting and the value.
struct AppChange: Equatable, Sendable {
    var setting: AppSetting
    var bot: AppSettingOption?
    /// Nil for an action.
    var old: AppSettingOption?
    var new: AppSettingOption
    /// The chat holds text that is not the user's, so the card says why it asks.
    var isMixed = false
}

/// What the card that asks shows. All words are the app's.
struct AppChangeCard: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        var label: String
        var old: String?
        var new: String

        var id: String { label }
        var line: String { old.map { "\($0) → \(new)" } ?? new }
        var spoken: String { old.map { "\(label), now \($0), then \(new)" } ?? "\(label), \(new)" }
    }

    var title: String
    var rows: [Row]
    var notes: [String]
    var yes: String
    var no: String

    /// For the places that show a question as plain text.
    var text: String { (rows.map { "\($0.label): \($0.line)" } + notes).joined(separator: "\n") }
}

/// What a card about a change that was made, or not, shows now.
enum AppChangeState: Equatable, Sendable {
    case done
    case undone
    case declined
    /// Someone changed the setting after the reply did, so there is nothing to undo.
    case changedSince
}

enum AppChangeLogic {
    static let mixedNote = "This chat contains text that you did not write here, such as a web page or a paste, so the app asks before every change."

    static func card(for change: AppChange) -> AppChangeCard {
        let isAccess = change.setting == .chatTools
        return AppChangeCard(
            title: question(change), rows: rows(change), notes: notes(change),
            yes: isAccess ? "Allow" : "Change", no: isAccess ? "Don’t Allow" : "Not Now")
    }

    private static func question(_ change: AppChange) -> String {
        if let bot = change.bot { return "Pause “\(bot.title)”?" }
        return switch change.setting {
        case .chatModel: "Use another model in this chat?"
        case .chatTools: change.new == AppSettingLogic.task ? "Turn on tools in this chat?" : "Turn off tools in this chat?"
        case .compactChat: "Compact this conversation?"
        default: "Change this setting?"
        }
    }

    private static func rows(_ change: AppChange) -> [AppChangeCard.Row] {
        // An action has no values.
        guard let old = change.old else { return [] }
        let label = change.setting == .chatModel ? "Model" : change.setting == .chatTools ? "Mode" : change.setting == .pauseBot ? "Status" : change.setting.title
        var rows = [AppChangeCard.Row(label: label, old: old.title, new: change.new.title)]
        if let price = price(change.new) { rows.append(AppChangeCard.Row(label: "Price in and out", old: self.price(old), new: price)) }
        return rows
    }

    static func price(_ option: AppSettingOption) -> String? {
        guard let input = option.inputPrice, let output = option.outputPrice else { return nil }
        return input == output ? input : "\(input) and \(output)"
    }

    private static func notes(_ change: AppChange) -> [String] {
        var notes: [String] = []
        switch change.setting {
        case .chatModel:
            if change.new.place == .anyRouter, change.new.outputPrice == nil { notes.append("The price is not known.") }
            if let output = change.new.outputPrice, output != "Free" { notes.append("Prices are for one million tokens. It uses your credit.") }
            if change.new.place == .anyRouter { notes.append("The messages of this chat go to AnyRouter and to the company that runs the model.") }
            if change.new.place == .apple { notes.append("The messages of this chat go to Apple’s servers.") }
            notes.append("Only this chat changes, not your default model.")
        case .chatTools where change.new == AppSettingLogic.task:
            notes.append("The model can then use the tools that are on in Settings. A tool that changes or sends something still asks.")
        case .compactChat:
            notes.append("The model of this chat sums up the older messages. They stay here for you to read.")
        case .pauseBot:
            notes.append("It does not run until you turn it on again.")
        default: break
        }
        if change.isMixed { notes.append(mixedNote) }
        return notes
    }

    /// The title of a card about a change that is over.
    static func title(of record: AppChangeRecord) -> String {
        if let bot = record.bot { return bot.title }
        return record.setting.title
    }

    static func detail(of record: AppChangeRecord, _ state: AppChangeState) -> String {
        guard let old = record.old else { return state == .declined ? "Not changed" : "Starts when this reply ends" }
        return switch state {
        case .done: "Was \(old.title), now \(record.new.title)"
        case .undone: "Back to \(old.title)"
        case .declined: "Not changed"
        case .changedSince: "Was changed again since, so there is nothing to undo"
        }
    }

    /// The note that a compaction leaves in the chat takes over from the card, with its own Undo.
    static func isShown(_ record: AppChangeRecord, isStreaming: Bool) -> Bool {
        record.setting != .compactChat || record.state == .declined || isStreaming
    }

    static func state(of record: AppChangeRecord, current: AppSettingOption?) -> AppChangeState {
        switch record.state {
        case .undone: .undone
        case .declined: .declined
        // An action has no value that could change.
        case .done: record.old == nil || current?.value == record.new.value ? .done : .changedSince
        }
    }

    static func canUndo(_ record: AppChangeRecord, current: AppSettingOption?) -> Bool {
        record.old != nil && state(of: record, current: current) == .done
    }

    /// The record after the user moved the control on the card. Undo still goes back to what was there before the reply.
    static func moved(_ record: AppChangeRecord, to option: AppSettingOption) -> AppChangeRecord {
        var record = record
        record.new = option
        record.state = record.old?.value == option.value ? .undone : .done
        return record
    }

    /// What a reply that takes the place of another keeps: the changes stay made, so the user can still undo them.
    static func kept(_ trace: AppControlTrace) -> AppControlTrace {
        AppControlTrace(changes: trace.changes.filter { $0.state == .done && $0.old != nil })
    }

    static func compacts(_ trace: AppControlTrace) -> Bool {
        trace.changes.contains { $0.setting == .compactChat && $0.state == .done }
    }

    static func pageTitle(_ row: AppPageRow) -> String {
        if let setting = row.setting { return setting.title }
        return row.bot?.title ?? row.screen.title
    }

    /// Nil when it would only say the title again.
    static func pageSubtitle(_ row: AppPageRow) -> String? {
        guard row.setting != nil else { return nil }
        return row.bot?.title ?? row.screen.title
    }

    static func symbol(of record: AppChangeRecord) -> String { record.setting.screen.symbol }
}

import Foundation

/// The commands that the user can type in the field (design AC-12). Each one is also a button somewhere.
enum SlashCommand: String, CaseIterable {
    case model, mode, context, compact, voice, new
    /// After "/mode ".
    case chat, task, thinking

    var word: String {
        switch self {
        case .chat, .task, .thinking: "/mode \(rawValue)"
        default: "/\(rawValue)"
        }
    }
}

enum SlashLogic {
    /// What the chat can do now.
    struct State: Equatable {
        var supportsTools = true
        var toolsEnabled = true
        var supportsThinking = true
        var thinkingEnabled = true
        var hasContext = true
        var canCompact = true
        var isStreaming = false
    }

    static let modePrefix = SlashCommand.mode.word + " "
    private static let main: [SlashCommand] = [.model, .mode, .context, .compact, .voice, .new]
    /// Fewer characters than the shortest command. Typing starts with them, and a pasted command is longer.
    private static let firstCharacters = 3

    /// Whether the user types a command. Words that the app, another app or a model put in the field are never one.
    static func isTyped(_ was: Bool, text: String) -> Bool { text.hasPrefix("/") && (was || text.count <= firstCharacters) }

    /// The rows for what is typed. Empty when it is no command, and then it is sent like any text.
    static func items(for text: String, state: State) -> [MentionItem] {
        let typed = text.lowercased()
        let commands: [SlashCommand] = typed.hasPrefix(modePrefix) ? [.chat, .task, .thinking] : main
        let start = trimmed(typed)
        return commands.filter { $0.word.hasPrefix(start) }.map { item($0, state: state) }
    }

    /// The command that is typed in full.
    static func command(in text: String) -> SlashCommand? {
        let typed = trimmed(text.lowercased())
        return SlashCommand.allCases.first { $0.word == typed }
    }

    /// Why the command cannot run now. Nil when it can.
    static func unavailableReason(_ command: SlashCommand, state: State) -> String? {
        switch command {
        case .model, .new: nil
        case .mode: state.supportsTools || state.supportsThinking ? nil : ComposerMention.noToolsReason
        case .chat, .task: state.supportsTools ? nil : ComposerMention.noToolsReason
        case .thinking: state.supportsThinking ? nil : "This model has no thinking switch"
        case .context: state.hasContext ? nil : "No messages yet"
        case .compact: state.isStreaming ? "After this reply" : state.canCompact ? nil : "Nothing to compact yet"
        case .voice: state.isStreaming ? "After this reply" : nil
        }
    }

    static func announcement(_ items: [MentionItem]) -> String {
        "\(items.count == 1 ? "1 command" : "\(items.count) commands"): \(items.map(\.title).joined(separator: ", "))"
    }

    private static func item(_ command: SlashCommand, state: State) -> MentionItem {
        MentionItem(
            kind: .command(command), title: title(command), trailing: command.word, icon: .symbol(symbol(command)),
            isOn: isOn(command, state: state), unavailableReason: unavailableReason(command, state: state))
    }

    private static func title(_ command: SlashCommand) -> String {
        switch command {
        case .model: "Model"
        case .mode: "Mode"
        case .context: "Context"
        case .compact: "Compact"
        case .voice: "Voice"
        case .new: "New chat"
        case .chat: ChatModeLogic.title(isTask: false)
        case .task: ChatModeLogic.title(isTask: true)
        case .thinking: "Thinking"
        }
    }

    private static func symbol(_ command: SlashCommand) -> String {
        switch command {
        case .model: "cpu"
        case .mode: "slider.horizontal.3"
        case .context: "chart.bar"
        case .compact: "rectangle.compress.vertical"
        case .voice: ComposerAction.voice.symbol
        case .new: "square.and.pencil"
        case .chat: ChatModeLogic.symbol(isTask: false)
        case .task: ChatModeLogic.symbol(isTask: true)
        case .thinking: "brain"
        }
    }

    /// Only the mode that is on says so. Thinking is a switch, so it says both.
    private static func isOn(_ command: SlashCommand, state: State) -> Bool? {
        switch command {
        case .chat: state.supportsTools && !state.toolsEnabled ? true : nil
        case .task: state.supportsTools && state.toolsEnabled ? true : nil
        case .thinking: state.supportsThinking ? state.thinkingEnabled : nil
        default: nil
        }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

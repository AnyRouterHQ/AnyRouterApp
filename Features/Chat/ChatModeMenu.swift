import SwiftUI

/// How this chat answers: Chat or Task (the chat's Tools switch), thinking and tools, in one place (D23).
struct ChatModeMenu: View {
    @Bindable var chat: ChatViewModel

    var body: some View {
        Menu {
            if chat.supportsTools {
                Section(ChatModeLogic.heading) {
                    mode(isTask: false)
                    mode(isTask: true)
                }
            }
            Section {
                if chat.supportsThinking {
                    Toggle("Enable Thinking", systemImage: "brain", isOn: Binding(
                        get: { chat.thinkingEnabled },
                        set: { chat.setThinkingEnabled($0) }
                    ))
                    .toggleStyle(.automatic)
                    .accessibilityIdentifier("chat.mode.thinking")
                }
                if chat.supportsTools, chat.toolsEnabled { ComposerToolsMenu(model: chat) }
            }
        } label: {
            Label("Mode", systemImage: "slider.horizontal.3")
            if chat.supportsTools { Text(ChatModeLogic.title(isTask: chat.toolsEnabled)) }
        }
        .accessibilityIdentifier("chat.mode")
    }

    /// The root's switch style would split a menu row into blank rows, so it takes the menu's own checkmark row.
    private func mode(isTask: Bool) -> some View {
        Toggle(isOn: Binding(get: { chat.toolsEnabled == isTask }, set: { _ in chat.setToolsEnabled(isTask) })) {
            Label(ChatModeLogic.title(isTask: isTask), systemImage: ChatModeLogic.symbol(isTask: isTask))
            Text(ChatModeLogic.caption(isTask: isTask))
        }
        .toggleStyle(.automatic)
        .accessibilityIdentifier("chat.mode.\(isTask ? "task" : "chat")")
    }
}

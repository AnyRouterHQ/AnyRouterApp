import SwiftUI

extension FocusedValues {
    @Entry var shell: ShellModel?
}

struct ShellCommands: Commands {
    @FocusedValue(\.shell) private var shell

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Chat") { shell?.newChat() }
                .keyboardShortcut("n")
                .disabled(shell == nil)
            // Not after `.textEditing`: that group goes away with the system's Find (`AppDelegate`).
            Button("Find Chats") { shell?.presentSearch() }
                .keyboardShortcut("f")
                .disabled(shell == nil)
        }
        CommandGroup(replacing: .sidebar) {
            Button("Toggle Sidebar") { shell?.requestSidebarToggle() }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .disabled(shell == nil)
        }
        CommandMenu("Model") {
            Button("Choose Model") { shell?.chooseModel() }
                .keyboardShortcut("k")
                .disabled(shell == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { shell?.presentSettings() }
                .keyboardShortcut(",")
                .disabled(shell == nil)
        }
    }
}

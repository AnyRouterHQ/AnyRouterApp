import SwiftUI

extension FocusedValues {
    @Entry var shell: ShellModel?
}

struct ShellCommands: Commands {
    @FocusedValue(\.shell) private var shell

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Chat") { shell?.newChat(closeSidebar: true) }
                .keyboardShortcut("n")
                .disabled(shell == nil)
        }
        CommandGroup(after: .textEditing) {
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
            Button("Choose Model") { shell?.isModelPickerPresented = true }
                .keyboardShortcut("k")
                .disabled(shell == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { shell?.presentSettings(closeSidebar: false) }
                .keyboardShortcut(",")
                .disabled(shell == nil)
        }
    }
}

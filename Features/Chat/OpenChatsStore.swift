import Foundation

/// Owns the open chats of this process: those on a screen, and those that still write a reply after the user left them.
/// A chat has one view model however many windows show it, so it keeps one writer, a reply does not end because its screen
/// goes away, and the screen that opens the chat again finds that reply and its Stop button. `AgentRunner` writes with a
/// view model of its own; `LiveReplies` keeps the two apart.
@MainActor
final class OpenChatsStore {
    static let shared = OpenChatsStore()

    private var chats: [UUID: ChatViewModel] = [:]
    /// The chat that each screen shows.
    private var screens: [UUID: UUID] = [:]
    private var windows: [UUID: Bool] = [:]

    var shown: Set<UUID> { Set(screens.values) }

    /// The chat with this id as it is now, or the one that `make` returns. The chat that the screen showed is left.
    func open(_ id: UUID, on screen: UUID, make: () -> ChatViewModel) -> ChatViewModel {
        let chat = chats[id] ?? make()
        chats[id] = chat
        let earlier = screens.updateValue(id, forKey: screen)
        if let earlier, earlier != id {
            chats[earlier]?.summarizeForMemory()
            left(earlier)
        }
        chat.comeBack()
        return chat
    }

    /// The screen is gone, or hidden behind another tab.
    func close(screen: UUID) {
        if let id = screens.removeValue(forKey: screen) { left(id) }
    }

    /// Messages that wait in a queue are sent only while a window of the app is active.
    func window(_ id: UUID, isActive: Bool?) {
        windows[id] = isActive
        let isForeground = windows.isEmpty || windows.values.contains(true)
        for chat in chats.values { chat.setForeground(isForeground) }
    }

    /// Someone else is signed in now, or nobody: what the earlier account pays for ends. A model on the device goes on.
    func accountChanged() {
        for chat in chats.values where chat.isWritingInCloud { chat.stop() }
    }

    /// The chat is about to be deleted.
    func delete(_ id: UUID) { chats.removeValue(forKey: id)?.stop() }

    func deleteAll() {
        for id in chats.keys { delete(id) }
    }

    private func left(_ id: UUID) {
        if !shown.contains(id) { chats[id]?.leave() }
        chats = chats.filter { shown.contains($0.key) || $0.value.isBusy }
    }
}

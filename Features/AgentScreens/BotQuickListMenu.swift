import SwiftUI

extension AgentStore {
    var quickList: [BotQuickListLogic.Entry] { BotQuickListLogic.entries(agents.map { row(for: $0, now: .now) }) }
}

/// The quick list in a SwiftUI menu: the sidebar row on iPad, and its actions for VoiceOver.
struct BotQuickListButtons: View {
    let entries: [BotQuickListLogic.Entry]
    let open: (String) -> Void
    let create: () -> Void

    var body: some View {
        ForEach(entries) { entry in
            Button { open(entry.id) } label: {
                Text(entry.name)
                if let note = entry.note { Text(note) }
            }
        }
        Button("New Bot", systemImage: "plus", action: create)
    }
}

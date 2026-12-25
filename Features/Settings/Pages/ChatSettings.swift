import SwiftUI

/// Settings > Chat: the pages about how chats answer and behave, one row each.
struct ChatSettings: View {
    var body: some View {
        List {
            ForEach(SettingsDestination.chatPages, id: \.self) { SettingsRow(destination: $0) }
        }
    }
}

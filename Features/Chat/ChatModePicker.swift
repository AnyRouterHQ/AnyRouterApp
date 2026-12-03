import SwiftUI

/// Chat or Task, above the composer on an empty chat. Task is agent mode: the chat's tools are on, so the model can search,
/// read pages and work in steps until the task is done. It is the same switch as Tools in the + menu, kept per chat.
struct ChatModePicker: View {
    @Binding var isTask: Bool

    var body: some View {
        Picker("Mode", selection: $isTask) {
            Text("Chat").tag(false)
            Text("Task").tag(true)
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
        .fixedSize()
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("composer.mode")
    }
}

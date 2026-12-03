import SwiftUI

/// Chat or Task, above the composer on an empty chat. Task is agent mode: the chat's tools are on, so the model can search,
/// read pages and work in steps until the task is done. It is the same switch as Tools in the + menu, kept per chat.
/// The caption under it says what the selected mode does.
struct ChatModePicker: View {
    @Binding var isTask: Bool

    var body: some View {
        VStack(spacing: 6) {
            Picker("Mode", selection: $isTask) {
                Text("Chat").tag(false)
                Text("Task").tag(true)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .fixedSize()
            .accessibilityIdentifier("composer.mode")
            Text(ChatModeLogic.caption(isTask: isTask))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("composer.mode.caption")
        }
        .frame(maxWidth: .infinity)
    }
}

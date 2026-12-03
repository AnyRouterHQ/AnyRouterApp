import SwiftUI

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

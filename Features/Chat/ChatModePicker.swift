import SwiftUI

struct ChatModePicker: View {
    @Binding var isTask: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 6) {
            Picker("Mode", selection: $isTask) {
                Text("Chat").tag(false)
                Text("Task").tag(true)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .fixedSize()
            .accessibilityHint(typeSize.isAccessibilitySize ? ChatModeLogic.caption(isTask: isTask) : "")
            .accessibilityIdentifier("composer.mode")
            // Three lines at the largest size, which left no room for the greeting. VoiceOver then reads it as the hint.
            if !typeSize.isAccessibilitySize {
                Text(ChatModeLogic.caption(isTask: isTask))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("composer.mode.caption")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

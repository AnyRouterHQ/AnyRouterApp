import SwiftUI
import UIKit

/// The field of Tasks and of a task: words by keyboard or voice, and Send. `accessory` stands over the words.
struct TaskField<Accessory: View>: View {
    @Binding var text: String
    let prompt: String
    /// The bot can take words now.
    let canSend: Bool
    let send: () -> Void
    @ViewBuilder let accessory: Accessory

    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @FocusState private var isFocused: Bool
    @State private var voiceGate: VoiceModel?

    var body: some View {
        VStack(spacing: 8) {
            if let error = app.dictation.errorMessage {
                StatusBanner(text: error, fix: app.dictation.needsPermission ? openIOSSettings : nil) { app.dictation.dismissError() }
            }
            if app.dictation.isActive { DictationBar(dictation: app.dictation, hub: app.voice) }
            VStack(alignment: .leading, spacing: 0) {
                accessory
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(prompt, text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($isFocused)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("task-field.input")
                    button
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .cardSurface()
        }
        // Like the system's bars, which stop growing: the list above has the full size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .readableWidth()
        .padding(.vertical, 8)
        .modifier(TaskFieldVoice(text: $text, gate: $voiceGate))
    }

    private var action: ComposerAction {
        ComposerAction.current(
            isStreaming: false, hasInput: !AgentTaskLogic.isBlank(text), hasAttachments: false, isDictating: app.dictation.isActive)
    }

    @ViewBuilder private var button: some View {
        if action == .send {
            Button { submit() } label: { Label(action.title, systemImage: action.symbol).labelStyle(.iconOnly).prominentLabel() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!canSend)
                .accessibilityIdentifier("task-field.send")
        } else {
            Button(action.title, systemImage: action == .voice ? "mic" : action.symbol) { speak() }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("task-field.voice")
        }
    }

    private func submit() {
        isFocused = false
        send()
    }

    private func speak() {
        app.speaker.stop()
        if !app.dictation.isActive, let offer = app.voice.voiceModeOffer() {
            voiceGate = offer
        } else {
            app.dictation.toggle(text: $text, hub: app.voice)
        }
    }

    private var openIOSSettings: StatusBanner.Fix {
        .init(title: "Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}

/// What voice input shows before it listens for the first time, and when it ends by itself. As in `Composer`.
private struct TaskFieldVoice: ViewModifier {
    @Binding var text: String
    @Binding var gate: VoiceModel?
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var listensAfterGate = false
    /// Another field for voice can wait behind this one, and only the one in sight may ask.
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { if scenePhase != .active { app.dictation.finish() } }
            .onAppear { isShown = true }
            .onDisappear {
                isShown = false
                app.dictation.cancel()
            }
            .sheet(isPresented: asks, onDismiss: {
                if app.dictation.phase == .idle { app.dictation.declineExplanation() }
            }) {
                VoicePermissionSheet(
                    onContinue: { app.dictation.confirmExplanation() }, onNotNow: { app.dictation.declineExplanation() })
            }
            .fullScreenCover(item: $gate, onDismiss: {
                guard listensAfterGate else { return }
                listensAfterGate = false
                app.dictation.begin(text: $text, hub: app.voice)
            }) { offer in
                VoiceModeGate(
                    model: offer, downloader: app.voice.downloader,
                    onReady: {
                        app.voice.select(offer)
                        listensAfterGate = true
                        gate = nil
                    },
                    onNotNow: {
                        app.voice.settings.voiceModeDeclined = true
                        gate = nil
                    })
            }
    }

    private var asks: Binding<Bool> {
        Binding(get: { isShown && app.dictation.showsExplanation }, set: { app.dictation.showsExplanation = $0 })
    }
}

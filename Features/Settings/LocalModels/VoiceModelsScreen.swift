import SwiftUI

struct VoiceModelsScreen: View {
    @Environment(AppState.self) private var app
    @State private var sampleIsPlaying = false

    private var hub: VoiceHub { app.voice }
    private var wanted: [VoiceLanguage] { VoiceModelsRules.wantedLanguages(deviceLanguages: Locale.preferredLanguages) }

    var body: some View {
        List {
            modelSection(.stt, title: "Speech to text", footer: VoiceModelsRules.speechFooter)
            tinyASRSection
            dictationSection
            modelSection(.tts, title: "Text to speech", footer: VoiceModelsRules.voiceFooter)
            speakingSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("voice.list")
        .onDisappear { if sampleIsPlaying { hub.textToSpeech(for: VoiceLanguage.device).engine.stop() } }
    }

    private func modelSection(_ kind: VoiceModelKind, title: String, footer: String) -> some View {
        let recommended = hub.recommended(kind)
        return Section {
            ForEach(hub.models(kind).filter { $0.engine != .tinyASR }) { model in
                VoiceModelRow(model: model, hub: hub, wanted: wanted, isRecommended: model.id == recommended?.id)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    /// The tinyasr packs for the person's languages, and the ones they have. The rest are a page away: there is one
    /// per language group.
    private var tinyASRSection: some View {
        let recommended = hub.recommended(.stt)
        let packs = hub.models(.stt).filter { $0.engine == .tinyASR }
        let shown = VoiceModelsRules.shownPacks(packs, wanted: wanted) {
            hub.isSelected($0) || hub.downloader.state(for: $0) != .notInstalled
        }
        return Section {
            ForEach(shown) { model in
                VoiceModelRow(model: model, hub: hub, wanted: wanted, isRecommended: model.id == recommended?.id)
            }
            NavigationLink("All language packs") {
                VoicePackList(packs: packs, hub: hub, wanted: wanted)
            }
            .accessibilityIdentifier("voice.tinyasr.all")
        } header: {
            Text("TinyASR")
        } footer: {
            Text(VoiceModelsRules.tinyASRFooter)
        }
    }

    private var dictationSection: some View {
        Section {
            Picker("Dictation language", selection: Binding(
                get: { hub.settings.forcedLanguage },
                set: { hub.settings.forcedLanguage = $0 }
            )) {
                Text("Detect").tag(VoiceLanguage?.none)
                ForEach(DictationRules.languageMenu(deviceLanguages: Locale.preferredLanguages), id: \.self) { language in
                    Text(language.name).tag(Optional(language))
                }
            }
            .accessibilityIdentifier("voice.dictationLanguage")
        } footer: {
            Text("The badge above the composer while you dictate changes the same setting.")
        }
    }

    private var speakingSection: some View {
        Section {
            Toggle("Read replies aloud", isOn: Binding(
                get: { hub.settings.readRepliesAloud },
                set: { hub.settings.readRepliesAloud = $0 }
            ))
            .formSwitches()
            .accessibilityIdentifier("voice.readAloud")
            Button(sampleIsPlaying ? "Stop" : "Test voice", systemImage: sampleIsPlaying ? "stop.circle" : "speaker.wave.2") {
                Task { await toggleSample() }
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("voice.test")
        } footer: {
            Text("The speaker button under a reply reads that reply whatever this switch says.")
        }
    }

    private func toggleSample() async {
        let speaker = app.speaker
        if sampleIsPlaying {
            hub.textToSpeech(for: VoiceLanguage.device).engine.stop()
            return
        }
        speaker.stop()
        let language = VoiceLanguage.device
        sampleIsPlaying = true
        defer { sampleIsPlaying = false }
        let engine = hub.textToSpeech(for: language).engine
        do {
            try await engine.speak(VoiceSamples.sentence(for: language), language: language)
        } catch {
            if case VoiceError.languageUnavailable(let missing) = error {
                speaker.setNotice(ReplySpeaker.missingVoiceNotice(missing))
            } else {
                speaker.setNotice(error.localizedDescription)
            }
        }
    }
}

/// Every pack, the ones for the person's languages first, searchable by language (TestFlight #121).
private struct VoicePackList: View {
    let packs: [VoiceModel]
    let hub: VoiceHub
    let wanted: [VoiceLanguage]
    @State private var query = ""

    var body: some View {
        List(VoiceModelsRules.listedPacks(packs, wanted: wanted, query: query)) { model in
            VoiceModelRow(model: model, hub: hub, wanted: wanted, isRecommended: false)
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Language")
        .navigationTitle("TinyASR")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("voice.tinyasr.list")
    }
}

private struct VoiceModelRow: View {
    let model: VoiceModel
    let hub: VoiceHub
    let wanted: [VoiceLanguage]
    let isRecommended: Bool
    @State private var confirmsDelete = false

    private var state: ModelDownloadState { hub.downloader.state(for: model) }
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 22

    var body: some View {
        let current = state
        let row = VoiceModelsRules.row(
            model, state: current, verdict: VoiceFit.verdict(model, memory: .current()), isDefault: hub.isSelected(model),
            isRecommended: isRecommended, wanted: wanted)
        HStack(spacing: 8) {
            Button { hub.select(model) } label: {
                ListRow(model.title, secondary: secondary(row, failed: current.isFailed)) {
                    ModelLogo(brand: .symbol(model.isSystem ? "iphone" : "waveform"), size: logoSize)
                } accessory: {
                    if row.isDefault { DefaultBadge() }
                    if row.isRecommended { Text("Recommended").font(.caption).foregroundStyle(.secondary) }
                    if let fraction = current.fraction {
                        ProgressView(value: fraction)
                            .progressViewStyle(.circular)
                            .accessibilityLabel("Downloading \(model.title)")
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!row.canSelect)
            accessory(row, state: current)
        }
        .rowActions {
            if row.canSelect { Button("Set as Default", systemImage: "checkmark.circle") { hub.select(model) } }
        } delete: {
            if row.canDelete { Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true } }
        }
        .confirmationDialog("Delete \(model.title)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { remove() }
        }
        .accessibilityElement(children: .contain)
        // Both sections have a System row, so the kind keeps each id unique.
        .accessibilityIdentifier("voice.row.\(model.kind.rawValue).\(model.id)")
    }

    private func secondary(_ row: VoiceModelsRules.Row, failed: Bool) -> Text {
        guard let note = row.note else { return Text(row.detail) }
        return Text(row.detail) + Text("\n") + Text(note).foregroundStyle(failed ? Color.red : Color.secondary)
    }

    @ViewBuilder
    private func accessory(_ row: VoiceModelsRules.Row, state: ModelDownloadState) -> some View {
        switch state {
        case .notInstalled, .failed:
            if row.canGet {
                Button { hub.downloader.start(model) } label: { Text(state.isFailed ? "Retry" : "Get") }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityLabel("Get \(model.title)")
            }
        case .installed:
            Image(systemName: row.isDefault ? "checkmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityLabel(row.isDefault ? "Default" : "Installed")
        case .downloading, .paused, .verifying:
            Button(role: .cancel) { hub.downloader.cancel(model) } label: { Text("Cancel") }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }

    private func remove() {
        if hub.isSelected(model) { hub.select(.system(model.kind)) }
        try? hub.downloader.delete(model)
        hub.forget(model)
    }
}

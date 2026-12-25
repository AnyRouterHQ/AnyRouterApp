import Observation
import SwiftUI

@MainActor @Observable
final class DictationController {
    private(set) var phase: DictationPhase = .idle
    private(set) var level: Float = 0
    private(set) var language: VoiceLanguage?
    private(set) var errorMessage: String?
    /// iOS keeps the microphone or speech recognition off for the app, which only its page in iOS Settings changes.
    private(set) var needsPermission = false
    var showsExplanation = false

    var isActive: Bool { phase != .idle }

    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let needsExplanation: @MainActor () -> Bool
    @ObservationIgnored private let requestPermissions: @MainActor () async throws -> Void
    @ObservationIgnored private var engine: (any SpeechToText)?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var text: Binding<String>?
    @ObservationIgnored private var hub: VoiceHub?
    @ObservationIgnored private var lastWritten: String?
    @ObservationIgnored private var silence = SilenceDetector()
    /// Bumped by every start and stop, so the end of an old session cannot reset a new one that reuses the same engine.
    @ObservationIgnored private var generation = 0

    init(
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        needsExplanation: @escaping @MainActor () -> Bool = {
            DictationRules.needsExplanation(microphone: VoicePermissions.microphone, speechRecognition: VoicePermissions.speechRecognition)
        },
        requestPermissions: @escaping @MainActor () async throws -> Void = { try await VoicePermissions.request() }
    ) {
        self.now = now
        self.needsExplanation = needsExplanation
        self.requestPermissions = requestPermissions
    }

    func toggle(text: Binding<String>, hub: VoiceHub) {
        switch phase {
        case .idle: begin(text: text, hub: hub)
        case .preparing, .listening: finish()
        case .finishing: break
        }
    }

    func begin(text: Binding<String>, hub: VoiceHub) {
        errorMessage = nil
        self.text = text
        self.hub = hub
        if needsExplanation() {
            showsExplanation = true
        } else {
            launch()
        }
    }

    func confirmExplanation() {
        showsExplanation = false
        launch()
    }

    func declineExplanation() {
        showsExplanation = false
        text = nil
        hub = nil
    }

    func finish() {
        guard phase == .preparing || phase == .listening, let engine else { return }
        phase = .finishing
        Task { await engine.finish() }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        engine?.cancel()
        reset()
    }

    func choose(language: VoiceLanguage?, hub: VoiceHub) {
        hub.settings.forcedLanguage = language
        guard isActive, let text else { return }
        cancel()
        begin(text: text, hub: hub)
    }

    func dismissError() { errorMessage = nil }

    private func launch() {
        guard let hub, let text else { return }
        generation += 1
        let session = generation
        phase = .preparing
        level = 0
        language = nil
        silence = SilenceDetector()
        lastWritten = nil
        let base = text.wrappedValue
        let forced = hub.settings.forcedLanguage
        let (engine, _) = hub.speechToText(for: forced)
        self.engine = engine
        let request = SpeechRequest(
            language: forced,
            candidates: VoiceRouting.candidates(lastUsed: hub.settings.lastLanguage, deviceLanguages: Locale.preferredLanguages))
        task = Task { await run(engine, request, base: base, session: session) }
    }

    private func run(_ engine: any SpeechToText, _ request: SpeechRequest, base: String, session: Int) async {
        do {
            try await requestPermissions()
            guard session == generation else { return }
            for try await event in engine.start(request) {
                guard session == generation else { return }
                handle(event, base: base)
            }
        } catch {
            if session == generation {
                errorMessage = error.localizedDescription
                switch error {
                case VoiceError.microphoneDenied, VoiceError.speechRecognitionDenied: needsPermission = true
                default: needsPermission = false
                }
            }
        }
        if session == generation { reset() }
    }

    private func handle(_ event: TranscriptEvent, base: String) {
        switch event {
        case .preparing:
            break
        case .language(let detected):
            language = detected
            hub?.settings.lastLanguage = detected
        case .level(let value):
            if phase == .preparing { phase = .listening }
            level = max(value, level * 0.6)
            if silence.observe(level: value, at: now()) { finish() }
        case .partial(let transcript):
            if phase == .preparing { phase = .listening }
            write(transcript, base: base)
        case .final(let transcript):
            write(transcript, base: base)
        }
    }

    private func write(_ transcript: String, base: String) {
        guard let text else { return }
        if let lastWritten, text.wrappedValue != lastWritten {
            cancel()
            return
        }
        let merged = DictationRules.merge(base: base, transcript: transcript)
        lastWritten = merged
        text.wrappedValue = merged
    }

    private func reset() {
        phase = .idle
        level = 0
        engine = nil
        task = nil
        text = nil
        hub = nil
        lastWritten = nil
    }
}

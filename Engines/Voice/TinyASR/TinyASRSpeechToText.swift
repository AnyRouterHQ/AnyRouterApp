import Foundation

/// The part of tinyasr the engine needs. `TinyASRLibraryRecognizer` is the only file that imports the library; tests
/// use a fake. Not Sendable on purpose: it lives inside one `TinyASRWorker`, which makes its calls one at a time.
protocol TinyASRRecognizer: AnyObject {
    /// The model's language codes, in its order.
    var codes: [String] { get }
    func startSession(code: String) throws
    /// 16 kHz mono samples in, the session's events (JSON) out.
    func push(_ samples: [Float]) -> String
    func finishSession() -> String
    func endSession()
}

typealias TinyASRLoader = @Sendable () throws -> sending any TinyASRRecognizer

/// The microphone, as 16 kHz mono float samples.
protocol TinyASRAudioSource: AnyObject, Sendable {
    func start(onSamples: @escaping @Sendable ([Float]) -> Void, onLevel: @escaping @Sendable (Float) -> Void) throws
    func stop()
}

/// Owns the loaded model (about 120 MB of RAM), so loading and recognition stay off the main thread.
actor TinyASRWorker {
    private let loader: TinyASRLoader
    private var recognizer: (any TinyASRRecognizer)?
    /// The dictation that holds the recognizer's one session. A late call of an earlier one does nothing.
    private var owner = 0

    init(loader: @escaping TinyASRLoader) { self.loader = loader }

    func codes() throws -> [String] { try loaded().codes }

    func start(_ run: Int, code: String) throws {
        let recognizer = try loaded()
        recognizer.endSession()
        try recognizer.startSession(code: code)
        owner = run
    }

    func push(_ run: Int, _ samples: [Float]) -> String? {
        run == owner ? recognizer?.push(samples) : nil
    }

    func finish(_ run: Int) -> String? {
        guard run == owner else { return nil }
        let events = recognizer?.finishSession()
        end(run)
        return events
    }

    func end(_ run: Int) {
        guard run == owner else { return }
        owner = 0
        recognizer?.endSession()
    }

    func unload() {
        guard owner == 0 else { return }
        recognizer = nil
    }

    private func loaded() throws -> any TinyASRRecognizer {
        if let recognizer { return recognizer }
        let new: any TinyASRRecognizer = try loader()
        recognizer = new
        return new
    }
}

/// Dictation with a downloaded tinyasr language pack: words appear while the person speaks. Nothing loads until the
/// first `start`, and the model is unloaded after an idle spell.
@MainActor
final class TinyASRSpeechToText: SpeechToText {
    let id: String

    private let model: VoiceModel
    private let worker: TinyASRWorker
    private let source: any TinyASRAudioSource
    private let audio: WhisperAudioHooks
    private let idleTimeout: Duration
    private var runs = 0
    private var session: Session?
    private var idleTask: Task<Void, Never>?

    @MainActor private final class Session {
        let out: AsyncThrowingStream<TranscriptEvent, Error>.Continuation
        let input: AsyncStream<[Float]>.Continuation
        var task: Task<Void, Never>?
        /// Set by `finish` and `cancel`: a microphone that has not started yet never does.
        var isStopped = false
        var isCancelled = false

        init(out: AsyncThrowingStream<TranscriptEvent, Error>.Continuation, input: AsyncStream<[Float]>.Continuation) {
            self.out = out
            self.input = input
        }
    }

    init(
        model: VoiceModel, loader: @escaping TinyASRLoader, source: any TinyASRAudioSource, audio: WhisperAudioHooks,
        idleTimeout: Duration = .seconds(60)
    ) {
        id = model.id
        self.model = model
        worker = TinyASRWorker(loader: loader)
        self.source = source
        self.audio = audio
        self.idleTimeout = idleTimeout
    }

    func supports(_ language: VoiceLanguage) async -> Bool { model.supports(language) }

    func start(_ request: SpeechRequest) -> AsyncThrowingStream<TranscriptEvent, Error> {
        cancel()
        idleTask?.cancel()
        idleTask = nil
        let (stream, out) = AsyncThrowingStream<TranscriptEvent, Error>.makeStream()
        let (samples, input) = AsyncStream<[Float]>.makeStream()
        let session = Session(out: out, input: input)
        self.session = session
        runs += 1
        let run = runs
        out.onTermination = { @Sendable _ in
            Task { @MainActor [weak self] in self?.ended(session) }
        }
        session.task = Task { await self.listen(session, run: run, request: request, samples: samples) }
        return stream
    }

    func finish() async {
        guard let session else { return }
        stop(session)
        await session.task?.value
    }

    func cancel() {
        guard let session else { return }
        self.session = nil
        session.isCancelled = true
        stop(session)
        session.out.finish()
    }

    private func stop(_ session: Session) {
        guard !session.isStopped else { return }
        session.isStopped = true
        source.stop()
        session.input.finish()
    }

    private func listen(_ session: Session, run: Int, request: SpeechRequest, samples: AsyncStream<[Float]>) async {
        let out = session.out
        var transcript = TinyASRTranscript()
        var audioActive = false
        do {
            out.yield(.preparing)
            let codes = try await worker.codes()
            guard let code = TinyASRLanguages.code(for: request.language, candidates: request.candidates, codes: codes) else {
                throw VoiceError.audioFailed("This speech model lists no language. Delete it and download it again.")
            }
            try await worker.start(run, code: code)
            out.yield(.language(TinyASRLanguages.voiceLanguage(fromCode: code)))
            if !session.isStopped {
                try audio.activate()
                audioActive = true
                let input = session.input
                try source.start(onSamples: { input.yield($0) }, onLevel: { out.yield(.level($0)) })
            }
            for await chunk in samples {
                if session.isCancelled { break }
                if let events = await worker.push(run, chunk) {
                    try transcript.apply(events)
                    out.yield(.partial(transcript.text))
                }
            }
            if session.isCancelled {
                await worker.end(run)
            } else {
                if let events = await worker.finish(run) { try transcript.apply(events) }
                out.yield(.final(transcript.text))
            }
            out.finish()
        } catch {
            source.stop()
            await worker.end(run)
            out.finish(throwing: error)
        }
        // A newer dictation may already use the audio session.
        if audioActive, self.session === session || self.session == nil { audio.deactivate() }
    }

    private func ended(_ session: Session) {
        if self.session === session { cancel() }
        idleTask?.cancel()
        idleTask = Task { [worker, idleTimeout] in
            try? await Task.sleep(for: idleTimeout)
            guard !Task.isCancelled else { return }
            await worker.unload()
        }
    }
}

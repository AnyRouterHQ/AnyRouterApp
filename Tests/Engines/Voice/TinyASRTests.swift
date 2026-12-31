import Foundation
import Testing
@testable import AnyRouter

/// Events as tinyasr 0.1.0 (API version 10) writes them for an English clip.
private enum TinyASRSamples {
    static let partial = #"[{"type":"partial","open":[{"text":"And","start":0.32,"end":0.48},{"text":"so!","start":0.48,"end":0.52}],"tail":[]}]"#
    static let commit = #"[{"type":"eou","at":2.44,"p":0.880},{"type":"commit","words":[{"text":"And","start":0.36,"end":0.40},{"text":"so.","start":0.68,"end":0.72}]},{"type":"partial","open":[],"tail":[{"text":"Ask","start":3.36,"end":3.84}]}]"#
    static let chinese = #"[{"type":"commit","words":[{"text":"你","start":0,"end":1},{"text":"好","start":1,"end":2,"join":true}]}]"#
}

struct TinyASRRulesTests {
    @Test func committedWordsStayAndAPartialIsReplaced() throws {
        var transcript = TinyASRTranscript()
        try transcript.apply(TinyASRSamples.partial)
        #expect(transcript.text == "And so!")
        try transcript.apply(TinyASRSamples.commit)
        #expect(transcript.text == "And so. Ask")
        try transcript.apply("[]")
        #expect(transcript.text == "And so. Ask")
    }

    @Test func wordsMarkedJoinHaveNoSpace() throws {
        var transcript = TinyASRTranscript()
        try transcript.apply(TinyASRSamples.chinese)
        #expect(transcript.text == "你好")
        try transcript.apply(#"[{"type":"replace","words":[{"text":"再见"}]}]"#)
        #expect(transcript.text == "再见")
    }

    @Test func theLanguageIsTheAskedOneThenACandidateThenTheModelsFirst() {
        let codes = ["nl", "no-Bokmål", "uz-Latn", "uz-Cyrl"]
        func code(_ language: String?, _ candidates: [String] = []) -> String? {
            TinyASRLanguages.code(for: language.map(VoiceLanguage.init), candidates: candidates.map(VoiceLanguage.init), codes: codes)
        }
        #expect(code("uz") == "uz-Latn")
        #expect(code(nil, ["ja", "nb"]) == "no-Bokmål")
        #expect(code(nil, ["ja"]) == "nl")
        #expect(TinyASRLanguages.code(for: nil, candidates: [], codes: []) == nil)
    }

    @Test func theBundledPacksAreOptInAndComeWithTheVoiceDetector() throws {
        let packs = try BundledVoiceCatalog.load().filter { $0.engine == .tinyASR }
        #expect(packs.count == 38)
        for pack in packs {
            #expect(pack.kind == .stt && !pack.detectsLanguage && pack.license == "Apache-2.0")
            #expect(pack.files.count == 2 && pack.files.contains { $0.path == "silero_vad.onnx.gz" })
            #expect(pack.files.allSatisfy { $0.sha256 != nil && $0.path.hasSuffix(".gz") })
            #expect(VoiceRouting.choose(kind: .stt, language: nil, selectedID: pack.id, installed: [pack.id], catalog: packs) == .model(pack))
        }
        #expect(VoiceFit.recommended(packs, kind: .stt, memory: .current()) == nil)
        #expect(VoiceModeGateLogic.options(packs, memory: .current()).isEmpty)
    }

    @Test func theSettingsListShowsThePacksOfTheWantedLanguagesAndTheKeptOnes() {
        let english = VoiceFixtures.model("en", languages: ["en"])
        let arabic = VoiceFixtures.model("ar", languages: ["ar"])
        let french = VoiceFixtures.model("fr", languages: ["fr"])
        let shown = VoiceModelsRules.shownPacks([english, arabic, french], wanted: [.english]) { $0.id == "fr" }
        #expect(shown.map(\.id) == ["en", "fr"])
    }

    @Test func aPackedFileUnpacksOnceAndADamagedOneIsRefused() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gzip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // `printf hello | gzip -n`
        let packed = try #require(Data(base64Encoded: "H4sIAAAAAAAAA8tIzcnJBwCGphA2BQAAAA=="))
        let source = folder.appending(path: "a.bin.gz")
        try packed.write(to: source)
        let target = try GzipFile.unpacked(source)
        #expect(target.lastPathComponent == "a.bin")
        #expect(try Data(contentsOf: target) == Data("hello".utf8))
        #expect(try GzipFile.unpacked(source) == target)

        let cut = folder.appending(path: "b.bin.gz")
        try packed.prefix(14).write(to: cut)
        #expect(throws: VoiceError.self) { try GzipFile.unpacked(cut) }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "b.bin").path))
    }
}

/// Answers every push with the next of its events.
private final class FakeTinyASRRecognizer: TinyASRRecognizer {
    let codes = ["en", "ru"]
    private var events = [TinyASRSamples.partial]
    func startSession(code: String) throws {}
    func push(_ samples: [Float]) -> String { events.isEmpty ? "[]" : events.removeFirst() }
    func finishSession() -> String { TinyASRSamples.commit }
    func endSession() {}
}

private final class FakeTinyASRSource: TinyASRAudioSource, @unchecked Sendable {
    private(set) var started = 0
    private(set) var stopped = 0
    var onSamples: (@Sendable ([Float]) -> Void)?

    func start(onSamples: @escaping @Sendable ([Float]) -> Void, onLevel: @escaping @Sendable (Float) -> Void) throws {
        started += 1
        self.onSamples = onSamples
        onSamples([0, 0])
    }

    func stop() { stopped += 1 }
}

@MainActor
struct TinyASRSpeechToTextTests {
    private func engine(_ source: FakeTinyASRSource, loader: @escaping TinyASRLoader = { FakeTinyASRRecognizer() }) -> TinyASRSpeechToText {
        TinyASRSpeechToText(
            model: VoiceFixtures.model("tinyasr-en-ru", languages: ["en", "ru"]), loader: loader, source: source, audio: .silent)
    }

    @Test func dictationStreamsPartialsAndEndsWithTheFinalText() async throws {
        let source = FakeTinyASRSource()
        let engine = engine(source)
        var events: [TranscriptEvent] = []
        for try await event in engine.start(SpeechRequest(language: nil, candidates: [VoiceLanguage("ru")])) {
            events.append(event)
            if case .partial = event { Task { await engine.finish() } }
        }
        #expect(events == [.preparing, .language(VoiceLanguage("ru")), .partial("And so!"), .final("And so. Ask")])
        #expect(source.started == 1 && source.stopped == 1)
    }

    @Test func finishingBeforeTheModelLoadedNeverStartsTheMicrophone() async throws {
        let source = FakeTinyASRSource()
        let engine = engine(source)
        let stream = engine.start(SpeechRequest(language: .english))
        await engine.finish()
        var last: TranscriptEvent?
        for try await event in stream { last = event }
        #expect(source.started == 0)
        #expect(last == .final("And so. Ask"))
    }

    @Test func aModelThatCannotLoadEndsWithItsError() async {
        let source = FakeTinyASRSource()
        let engine = engine(source, loader: { throw VoiceError.audioFailed("broken") })
        await #expect(throws: VoiceError.audioFailed("broken")) {
            for try await _ in engine.start(SpeechRequest(language: .english)) {}
        }
        #expect(source.started == 0)
    }

    @Test func aCancelEndsTheStreamWithoutAFinalText() async throws {
        let source = FakeTinyASRSource()
        let engine = engine(source)
        let stream = engine.start(SpeechRequest(language: .english))
        engine.cancel()
        for try await event in stream {
            if case .final = event { Issue.record("a cancelled dictation must not write text") }
        }
    }
}

import AVFoundation
import CTinyASR
import Foundation

/// tinyasr through its C API, loaded from the folder the voice downloader filled. The only file that imports it.
final class TinyASRLibraryRecognizer: TinyASRRecognizer {
    private let models: OpaquePointer
    private var session: OpaquePointer?
    let codes: [String]

    private init(models: OpaquePointer) {
        self.models = models
        codes = (0..<tinyasr_lang_count(models)).compactMap { index in
            tinyasr_lang(models, index).map { String(cString: $0) }
        }
    }

    deinit {
        endSession()
        tinyasr_free(models)
    }

    /// The library reads uncompressed files, so the downloads are unpacked beside themselves on first use.
    static func load(folder: URL) throws -> sending any TinyASRRecognizer {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard let pack = files.first(where: { $0.lastPathComponent.hasSuffix(".tzf.gz") }),
              let vad = files.first(where: { $0.lastPathComponent.hasSuffix(".onnx.gz") }) else {
            throw VoiceError.audioFailed("This speech model is incomplete. Delete it and download it again.")
        }
        var error = [CChar](repeating: 0, count: 512)
        let capacity = error.count
        let packPath = try GzipFile.unpacked(pack).path
        let vadPath = try GzipFile.unpacked(vad).path
        guard let models = tinyasr_load_file(packPath, vadPath, &error, capacity) else {
            throw VoiceError.audioFailed("The speech model could not load: \(message(error))")
        }
        // Its steps wait for their slowest thread, so the fast cores only (tinyasr.h).
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0) == 0, cores > 1 {
            tinyasr_set_threads(models, UInt32(cores))
        }
        return TinyASRLibraryRecognizer(models: models)
    }

    func startSession(code: String) throws {
        var error = [CChar](repeating: 0, count: 512)
        let capacity = error.count
        guard let session = tinyasr_session_new(models, code, nil, 0, 0, &error, capacity) else {
            throw VoiceError.audioFailed("Recognition could not start: \(Self.message(error))")
        }
        self.session = session
    }

    func push(_ samples: [Float]) -> String {
        guard let session else { return "[]" }
        return samples.withUnsafeBufferPointer { buffer in
            tinyasr_session_push(session, buffer.baseAddress, buffer.count).map { String(cString: $0) } ?? "[]"
        }
    }

    func finishSession() -> String {
        guard let session else { return "[]" }
        return tinyasr_session_finish(session).map { String(cString: $0) } ?? "[]"
    }

    func endSession() {
        guard let session else { return }
        tinyasr_session_free(session)
        self.session = nil
    }

    private static func message(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// The microphone in the format tinyasr reads. Used from the engine on the main actor only.
final class TinyASRMicrophone: TinyASRAudioSource, @unchecked Sendable {
    private let capture = MicrophoneCapture()

    func start(onSamples: @escaping @Sendable ([Float]) -> Void, onLevel: @escaping @Sendable (Float) -> Void) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            throw VoiceError.audioFailed("This microphone format is not supported.")
        }
        try capture.start(target: format, onBuffer: { buffer in
            guard let samples = buffer.floatChannelData?[0] else { return }
            onSamples(Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))))
        }, onLevel: onLevel)
    }

    func stop() { capture.stop() }
}

extension TinyASRSpeechToText {
    static func installed(model: VoiceModel, folder: URL) -> TinyASRSpeechToText {
        TinyASRSpeechToText(
            model: model, loader: { try TinyASRLibraryRecognizer.load(folder: folder) }, source: TinyASRMicrophone(),
            audio: .system)
    }
}

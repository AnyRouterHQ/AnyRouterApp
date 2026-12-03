import Foundation

/// The part of the neural voice the engine needs: say a sentence out loud. The TTSKit-backed one is the only file that
/// imports TTSKit; tests use a fake. TTSKit declares itself Sendable and the engine plays one sentence at a time, so a
/// backend is shared between the engine's tasks.
protocol TTSBackend: Sendable {
    func speak(_ text: String, language: TTSKitLanguage) async throws
    func unload() async
}

typealias TTSBackendLoader = @Sendable () async throws -> any TTSBackend

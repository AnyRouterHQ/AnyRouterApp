@preconcurrency import AVFoundation
import Foundation
@testable import AnyRouter

@MainActor
final class FakeCameraController: CameraController {
    var hasCamera = true
    var authorization: CameraPermission = .authorized
    var hasFlash = true
    var grantsAccess = true
    var startError: (any Error)?
    var flipError: (any Error)?
    var results: [Result<Data, any Error>] = []
    var holdsCapture = false

    private(set) var requestCount = 0
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var flipCount = 0
    private(set) var lastFlash: Bool?
    private(set) var isWaiting = false
    private var gate: CheckedContinuation<Void, Never>?

    func requestAccess() async -> Bool {
        requestCount += 1
        authorization = grantsAccess ? .authorized : .denied
        return grantsAccess
    }

    func start() async throws {
        startCount += 1
        if let startError { throw startError }
    }

    func stop() async { stopCount += 1 }

    func flip() async throws {
        flipCount += 1
        if let flipError { throw flipError }
        hasFlash.toggle()
    }

    func capture(flash: Bool) async throws -> Data {
        lastFlash = flash
        if holdsCapture {
            isWaiting = true
            await withCheckedContinuation { gate = $0 }
            isWaiting = false
        }
        guard !results.isEmpty else { throw CameraFailure.captureFailed }
        return try results.removeFirst().get()
    }

    func release() {
        gate?.resume()
        gate = nil
    }

    /// What the model gave to be told about pages. A test calls it as the camera would for each frame.
    private(set) var onPage: (@MainActor (CameraPage?) -> Void)?

    func watchPage(_ onPage: @escaping @MainActor (CameraPage?) -> Void) { self.onPage = onPage }

    func bindPreview(_ layer: AVCaptureVideoPreviewLayer) {}
    func updatePreviewRotation() {}
}

import Foundation
import Observation

/// Drives the full-screen camera: permission, the photos taken this visit, flash and errors.
@MainActor @Observable
final class CameraCaptureModel {
    private(set) var permission: CameraPermission = .notDetermined
    private(set) var shots: [CameraShot] = []
    private(set) var isCapturing = false
    private(set) var hasFlash = false
    private(set) var flashOn = false
    private(set) var errorText: String?

    private let controller: any CameraController
    private let limit: Int
    private let makeID: () -> UUID

    init(controller: any CameraController, limit: Int, makeID: @escaping () -> UUID = UUID.init) {
        self.controller = controller
        self.limit = limit
        self.makeID = makeID
    }

    var photos: [Data] { shots.map(\.data) }

    var canTake: Bool {
        CameraLogic.canTakePhoto(permission: permission, shots: shots.count, limit: limit, isCapturing: isCapturing)
    }

    /// Asks for access when it was never asked, then starts. Safe to call again, for example after Settings.
    func open() async {
        permission = currentPermission()
        if permission == .notDetermined {
            _ = await controller.requestAccess()
            permission = currentPermission()
        }
        guard permission == .authorized else { return }
        do {
            try await controller.start()
            hasFlash = controller.hasFlash
        } catch {
            errorText = CameraLogic.startFailedText
        }
    }

    func takePhoto() async {
        guard canTake else { return }
        isCapturing = true
        defer { isCapturing = false }
        do {
            let data = try await controller.capture(flash: flashOn)
            shots = CameraLogic.adding(data, to: shots, limit: limit, id: makeID())
            errorText = nil
        } catch {
            errorText = CameraLogic.captureFailedText
        }
    }

    func toggleFlash() {
        guard hasFlash else { return }
        flashOn.toggle()
    }

    func flip() async {
        do {
            try await controller.flip()
            hasFlash = controller.hasFlash
            if !hasFlash { flashOn = false }
        } catch {
            errorText = CameraLogic.flipFailedText
        }
    }

    func remove(_ id: UUID) { shots = CameraLogic.removing(id, from: shots) }

    func close() async { await controller.stop() }

    private func currentPermission() -> CameraPermission {
        CameraLogic.permission(controller.authorization, hasCamera: controller.hasCamera)
    }
}

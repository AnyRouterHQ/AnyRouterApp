import Foundation
import Observation

@MainActor @Observable
final class CameraCaptureModel {
    private(set) var permission: CameraPermission = .notDetermined
    private(set) var shots: [CameraShot] = []
    private(set) var isCapturing = false
    private(set) var hasFlash = false
    private(set) var flashOn = false
    private(set) var errorText: String?
    /// The page the camera sees now, for the outline over the preview. Only a camera that scans pages sets it.
    private(set) var page: CameraPage?
    /// A page held still was photographed without a tap. The screen then hands the photo over and closes.
    private(set) var capturedPage = false
    /// The photo of a page that is being taken without a tap.
    private(set) var pageCapture: Task<Void, Never>?
    private var steadiness = PageSteadiness()

    private let controller: any CameraController
    private let limit: Int
    private let makeID: () -> UUID
    private let scansPages: Bool
    private let clock: () -> TimeInterval

    /// `scansPages` is the Paper app's camera: it looks for a page and photographs it once it is held still. The
    /// composer and Decisions never set it, so their camera only shoots on a tap.
    init(
        controller: any CameraController, limit: Int, scansPages: Bool = false, makeID: @escaping () -> UUID = UUID.init,
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.controller = controller
        self.limit = limit
        self.scansPages = scansPages
        self.makeID = makeID
        self.clock = clock
    }

    var photos: [Data] { shots.map(\.data) }

    var canTake: Bool {
        CameraLogic.canTakePhoto(permission: permission, shots: shots.count, limit: limit, isCapturing: isCapturing)
    }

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
            if scansPages { controller.watchPage { [weak self] in self?.saw($0) } }
        } catch {
            errorText = CameraLogic.startFailedText
        }
    }

    /// The camera looked at a frame and found a page, or none. A page that cannot be photographed now counts as none.
    func saw(_ page: CameraPage?) {
        self.page = page
        let next = CameraLogic.steadiness(steadiness, seeing: canTake ? page : nil, at: clock())
        steadiness = next.state
        if next.capture { pageCapture = Task { await takePagePhoto() } }
    }

    private func takePagePhoto() async {
        let before = shots.count
        await takePhoto()
        capturedPage = shots.count > before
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
        // No camera wins over any authorization: a Simulator or an iPad without one cannot be fixed in Settings.
        controller.hasCamera ? controller.authorization : .unavailable
    }
}

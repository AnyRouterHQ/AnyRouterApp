@preconcurrency import AVFoundation
import Foundation
import Vision

enum CameraFailure: Error, Equatable { case noCamera, cannotConfigure, captureFailed }

@MainActor
protocol CameraController: AnyObject {
    var hasCamera: Bool { get }
    var authorization: CameraPermission { get }
    var hasFlash: Bool { get }
    func requestAccess() async -> Bool
    func start() async throws
    func stop() async
    func flip() async throws
    func capture(flash: Bool) async throws -> Data
    func bindPreview(_ layer: AVCaptureVideoPreviewLayer)
    func updatePreviewRotation()
    /// Looks for a page in the camera feed and reports its corners in the preview, or nil when no page is in view.
    func watchPage(_ onPage: @escaping @MainActor (CameraPage?) -> Void)
}

@MainActor
final class AVCameraController: CameraController {
    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var configured = false
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    /// The system keeps the delegate only weakly while a photo is in flight.
    private var inFlight: PhotoDelegate?
    private let videoOutput = AVCaptureVideoDataOutput()
    private var watcher: PageWatcher?

    var hasCamera: Bool { Self.isAvailable }

    var authorization: CameraPermission {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .restricted
        }
    }

    var hasFlash: Bool { photoOutput.supportedFlashModes.contains(.on) }

    func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }

    func start() async throws {
        if !configured { try configure() }
        let session = session
        await Task.detached { session.startRunning() }.value
    }

    func stop() async {
        let session = session
        await Task.detached { session.stopRunning() }.value
    }

    func flip() async throws {
        guard let current = input else { throw CameraFailure.noCamera }
        let position: AVCaptureDevice.Position = current.device.position == .front ? .back : .front
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else { return }
        let replacement = try makeInput(device)
        session.beginConfiguration()
        session.removeInput(current)
        guard session.canAddInput(replacement) else {
            session.addInput(current)
            session.commitConfiguration()
            throw CameraFailure.cannotConfigure
        }
        session.addInput(replacement)
        session.commitConfiguration()
        input = replacement
        rebuildRotation()
    }

    func capture(flash: Bool) async throws -> Data {
        guard configured else { throw CameraFailure.noCamera }
        if let rotation, let connection = photoOutput.connection(with: .video),
           connection.isVideoRotationAngleSupported(rotation.videoRotationAngleForHorizonLevelCapture) {
            connection.videoRotationAngle = rotation.videoRotationAngleForHorizonLevelCapture
        }
        // JPEG only: Decisions accepts PNG, JPEG and WebP, and the camera default may be HEIC.
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.flashMode = flash && hasFlash ? .on : .off
        defer { inFlight = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let delegate = PhotoDelegate(continuation)
            inFlight = delegate
            photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    func bindPreview(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        layer.session = session
        rebuildRotation()
    }

    func updatePreviewRotation() {
        guard let rotation, let connection = previewLayer?.connection else { return }
        let angle = rotation.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }

    func watchPage(_ onPage: @escaping @MainActor (CameraPage?) -> Void) {
        guard watcher == nil, session.canAddOutput(videoOutput) else { return }
        let watcher = PageWatcher { [weak self] page in
            Task { @MainActor in onPage(page.flatMap { self?.inPreview($0) }) }
        }
        self.watcher = watcher
        videoOutput.setSampleBufferDelegate(watcher, queue: watcher.queue)
        session.beginConfiguration()
        session.addOutput(videoOutput)
        session.commitConfiguration()
    }

    /// A page in the camera's own frame, as fractions of the preview. The layer knows the rotation, the mirroring and
    /// the part of the frame that the fill cuts off.
    private func inPreview(_ page: CameraPage) -> CameraPage? {
        guard let layer = previewLayer, layer.bounds.width > 0, layer.bounds.height > 0 else { return nil }
        let bounds = layer.bounds
        func place(_ point: CGPoint) -> CGPoint {
            let onLayer = layer.layerPointConverted(fromCaptureDevicePoint: point)
            return CGPoint(x: onLayer.x / bounds.width, y: onLayer.y / bounds.height)
        }
        return CameraPage(
            topLeft: place(page.topLeft), topRight: place(page.topRight),
            bottomRight: place(page.bottomRight), bottomLeft: place(page.bottomLeft))
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video) else { throw CameraFailure.noCamera }
        let newInput = try makeInput(device)
        guard session.canAddInput(newInput), session.canAddOutput(photoOutput) else { throw CameraFailure.cannotConfigure }
        session.beginConfiguration()
        session.sessionPreset = .photo
        session.addInput(newInput)
        session.addOutput(photoOutput)
        session.commitConfiguration()
        input = newInput
        configured = true
        rebuildRotation()
    }

    private func makeInput(_ device: AVCaptureDevice) throws -> AVCaptureDeviceInput {
        do { return try AVCaptureDeviceInput(device: device) } catch { throw CameraFailure.cannotConfigure }
    }

    /// The coordinator belongs to one device, so it is made again after a flip.
    private func rebuildRotation() {
        guard let device = input?.device else { return }
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        updatePreviewRotation()
    }
}

/// Answers one capture. JPEG-only settings give exactly one callback.
private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let continuation: CheckedContinuation<Data, any Error>

    init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        if error == nil, let data = photo.fileDataRepresentation() {
            continuation.resume(returning: data)
        } else {
            continuation.resume(throwing: CameraFailure.captureFailed)
        }
    }
}

/// Finds the page in camera frames, on its own queue. Frames that come sooner than `pageReadInterval` are skipped, and
/// the camera drops the ones that arrive while a frame is being read.
private final class PageWatcher: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "camera.page")
    private let onPage: @Sendable (CameraPage?) -> Void
    /// Only touched on `queue`.
    private var lastRead = -Double.infinity

    init(onPage: @escaping @Sendable (CameraPage?) -> Void) { self.onPage = onPage }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time - lastRead >= CameraLogic.pageReadInterval, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastRead = time
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([request])
        // Vision counts from the bottom left, the camera from the top left.
        func flipped(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: 1 - point.y) }
        onPage(request.results?.first.map { found in
            CameraPage(
                topLeft: flipped(found.topLeft), topRight: flipped(found.topRight),
                bottomRight: flipped(found.bottomRight), bottomLeft: flipped(found.bottomLeft))
        })
    }
}

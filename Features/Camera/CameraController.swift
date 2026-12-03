@preconcurrency import AVFoundation
import Foundation

enum CameraFailure: Error, Equatable { case noCamera, cannotConfigure, captureFailed }

/// The camera as the capture model sees it. The real one wraps AVFoundation; tests use a fake.
@MainActor
protocol CameraController: AnyObject {
    var hasCamera: Bool { get }
    var authorization: CameraAuthorization { get }
    var hasFlash: Bool { get }
    func requestAccess() async -> Bool
    /// Idempotent: configures once, then (re)starts the session.
    func start() async throws
    func stop() async
    /// Back and front. Does nothing when the device has only one camera.
    func flip() async throws
    /// JPEG bytes.
    func capture(flash: Bool) async throws -> Data
    /// Shows the session in the layer and keeps its rotation right.
    func bindPreview(_ layer: AVCaptureVideoPreviewLayer)
    func updatePreviewRotation()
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

    var hasCamera: Bool { Self.isAvailable }

    var authorization: CameraAuthorization {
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

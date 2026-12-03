@preconcurrency import AVFoundation
import SwiftUI
import UIKit

/// The one full-screen camera: several photos per visit, flash, flip, and a clear message when access is off.
/// `onFinish` gets every kept photo once, then the view closes itself.
struct CameraCaptureView: View {
    var onFinish: ([Data]) -> Void
    private let controller: any CameraController
    @State private var model: CameraCaptureModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(limit: Int, controller: any CameraController = AVCameraController(), onFinish: @escaping ([Data]) -> Void) {
        self.onFinish = onFinish
        self.controller = controller
        _model = State(initialValue: CameraCaptureModel(controller: controller, limit: limit))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                content
                VStack(spacing: 8) {
                    if let error = model.errorText {
                        Text(error)
                            .font(.footnote)
                            .padding(8)
                            .background(.regularMaterial, in: .rect(cornerRadius: 10))
                            .accessibilityIdentifier("camera.error")
                    }
                    if !model.shots.isEmpty { strip }
                }
                .padding(.bottom, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(CameraLogic.useTitle(count: model.shots.count), role: .confirm) {
                        onFinish(model.photos)
                        dismiss()
                    }
                    .disabled(model.shots.isEmpty)
                    .accessibilityIdentifier("camera.use")
                }
                ToolbarItemGroup(placement: .bottomBar) { controls }
            }
        }
        .task { await model.open() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.open() } }
        }
        .onDisappear { Task { await model.close() } }
    }

    @ViewBuilder private var content: some View {
        switch model.permission {
        case .authorized:
            CameraPreview(controller: controller)
                .ignoresSafeArea()
                .accessibilityIdentifier("camera.preview")
        case .notDetermined:
            Color.black.ignoresSafeArea()
        case .denied, .restricted, .unavailable:
            unavailableView
        }
    }

    private var unavailableView: some View {
        ContentUnavailableView {
            Label("No camera", systemImage: "camera.badge.ellipsis")
        } description: {
            Text(CameraLogic.message(for: model.permission) ?? "")
        } actions: {
            if model.permission == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: url).accessibilityIdentifier("camera.settings")
            }
        }
        .accessibilityIdentifier(model.permission == .unavailable ? "camera.unavailable" : "camera.denied")
    }

    @ViewBuilder private var controls: some View {
        if model.hasFlash {
            Button("Flash", systemImage: model.flashOn ? "bolt.fill" : "bolt.slash") { model.toggleFlash() }
                .labelStyle(.iconOnly)
                .accessibilityValue(model.flashOn ? "On" : "Off")
                .accessibilityIdentifier("camera.flash")
        }
        Spacer()
        Button { Task { await model.takePhoto() } } label: {
            Label("Take photo", systemImage: "circle.inset.filled").labelStyle(.iconOnly).font(.largeTitle)
        }
        .disabled(!model.canTake)
        .accessibilityIdentifier("camera.shutter")
        Spacer()
        Button("Flip camera", systemImage: "arrow.triangle.2.circlepath.camera") { Task { await model.flip() } }
            .labelStyle(.iconOnly)
            .disabled(model.permission != .authorized)
            .accessibilityIdentifier("camera.flip")
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(model.shots) { shot in
                    CameraShotThumbnail(data: shot.data) { model.remove(shot.id) }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// SwiftUI has no camera preview, so this is a small UIKit layer host.
private struct CameraPreview: UIViewRepresentable {
    let controller: any CameraController

    final class Host: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        var onLayout: (@MainActor () -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        if let layer = host.previewLayer {
            layer.videoGravity = .resizeAspectFill
            controller.bindPreview(layer)
        }
        host.onLayout = { [controller] in controller.updatePreviewRotation() }
        return host
    }

    func updateUIView(_ host: Host, context: Context) {}
}

/// A small preview of one shot with its remove button.
private struct CameraShotThumbnail: View {
    let data: Data
    let remove: () -> Void
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
            }
        }
        .frame(width: 88, height: 88)
        .clipShape(.rect(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            Button(action: remove) {
                Label("Remove photo", systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
        }
        .task(id: data) {
            image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 176, height: 176))
        }
    }
}

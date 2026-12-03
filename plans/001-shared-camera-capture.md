# Plan 001: One shared live camera for the composer, Decisions and Extract

> **Executor instructions**: Follow this plan step by step. Run every
> verification command and confirm the expected result before moving to the
> next step. If anything in the "STOP conditions" section occurs, stop and
> report — do not improvise. When done, update the status row for this plan
> in `plans/README.md` — unless a reviewer dispatched you and told you they
> maintain the index.
>
> **Drift check (run first)**: `git diff --stat 47c564b..HEAD -- Features/Decisions Features/Attachments/AttachmentViews.swift Features/Chat/Composer.swift Features/Extract Tests/Features UITests/PhotoDecisionTests.swift UITests/ChromeTests.swift project.yml PLAN.md`
> If any in-scope file changed since this plan was written, compare the
> "Current state" excerpts against the live code before proceeding; on a
> mismatch, treat it as a STOP condition.

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: MED (AVFoundation + Swift 6 concurrency written without a local compiler; CI is the only gate, and the Simulator has no camera)
- **Depends on**: none (plan 002, the OCR app, depends on this one)
- **Category**: tech-debt
- **Planned at**: commit `47c564b`, 2026-12-03

## Why this matters

The app has two unrelated cameras. The composer uses `UIImagePickerController` (one shot, then it closes). Decisions uses a hand-rolled `AVCaptureSession` in an inline 280pt panel whose capture errors are dropped silently and whose "denied" text is one generic string. The OCR app of plan 002 needs a third. One full-screen camera with a tested permission state machine, several shots per visit, a flash switch, correct rotation and visible errors replaces both, so every photo entry point behaves the same and the OCR app can reuse it. The document scanner (VisionKit) stays for multi-page scans.

## Current state

Files and what they do:

- `Features/Decisions/DecisionCameraView.swift` (79 lines): `DecisionCamera` (AVCaptureSession + `AVCapturePhotoOutput`), private `DecisionCameraPreview` (UIViewRepresentable), `DecisionCameraPanel` (inline view). To delete.
- `Features/Attachments/AttachmentViews.swift:143-178` — `CameraPicker` (UIImagePickerController). To delete; the rest of the file stays.
- `Features/Chat/Composer.swift` — three call sites (lines 217-222, 407-408, 418-419).
- `Features/Decisions/DecisionPhotoSection.swift` — call sites at lines 54-56, 67-70.
- `Features/Extract/DocumentScanner.swift` — VisionKit scanner used by `ExtractScreen.swift:86,127`. KEEP, do not touch.
- `project.yml:77` — `NSCameraUsageDescription` already exists. No change needed.

Excerpts (copied from the live code):

`DecisionCameraView.swift:15-25` (start fails the second time: the same device input cannot be added twice, so `canAddInput` is false and the caller shows "unavailable"):
```swift
func start() async -> Bool {
    guard await AVCaptureDevice.requestAccess(for: .video),
          let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
          let input = try? AVCaptureDeviceInput(device: device),
          session.canAddInput(input), session.canAddOutput(output) else { return false }
```
`DecisionCameraView.swift:35-40` (a capture error is swallowed):
```swift
nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    guard error == nil, let data = photo.fileDataRepresentation() else { return }
    Task { @MainActor in self.onPhoto?(data) }
}
```
`DecisionCameraView.swift:73-76` (generic denied text): `Label("The camera is off or missing. Allow it in Settings, or add a photo instead.", systemImage: "camera.badge.ellipsis")`

`Composer.swift:217-222`:
```swift
.fullScreenCover(isPresented: $showsCamera) {
    CameraPicker {
        if readsText { model.readText(from: [$0]) } else { model.attachImages([(data: $0, filename: "Photo.jpg")]) }
        readsText = false
    }
    .ignoresSafeArea()
}
```
`Composer.swift:407-408, 418-419`: `Button("Camera", systemImage: "camera") { readsText = false; showsCamera = true }.disabled(!CameraPicker.isAvailable).accessibilityIdentifier("composer.add-camera")` and the same with `readsText = true` and id `composer.read-camera`. Photos from the picker already go through `model.readText(from: images.map(\.data))` / `model.attachImages(images)` (Composer.swift:388), where `images: [(data: Data, filename: String)]` (ChatViewModel.swift:326). `model.pending` (ChatViewModel.swift:36) holds the attachments already added; the cap is `AttachmentLogic.maxPerMessage` (10).

`DecisionPhotoSection.swift:54-56, 67-70`:
```swift
if showsCamera {
    DecisionCameraPanel { data in Task { await store.addImages([data]) } } onClose: { showsCamera = false }
}
...
private var cameraButton: some View {
    Button("Camera", systemImage: "camera") { showsCamera = true }
        .disabled(!CameraPicker.isAvailable)
}
```
`DecisionsStore.addImages(_:) async` (DecisionsStore.swift:140) takes `[Data]` and enforces `DecisionsLogic.maxImages` (4) through `DecisionsLogic.slots(adding:held:)`.

Conventions to match:

- Logic is a pure `enum` with static functions in a `*Logic.swift` file; the coverage gate (`scripts/coverage-gate.sh`, globs `Features/*Logic.swift`, `Features/*Store.swift`, `Features/*Model.swift`) demands 100% lines, and each `?? fallback` autoclosure counts as a line. Exemplars: `Features/Decisions/DecisionsLogic.swift`, `Features/Attachments/AttachmentLogic.swift`. Views are thin and are not gated.
- Swift file names must be unique per target (`scripts/source-check.sh`). No type named `Attachment/Test/Tag/Issue/Trait/Confirmation`.
- `.foregroundColor(`, `Color(red:`, `Color(hex` are banned in `Features/`. Prominent buttons need `.prominentLabel()` on the label.
- AGENTS.md "Design rule: native first": system toolbar buttons with roles, semantic colors, Dynamic Type styles, 44x44pt hit areas. `.glassEffect` only on custom floating controls. A custom view needs a one-line comment saying why. `scripts/native-ratchet.sh` counts `RoundedRectangle(cornerRadius`, `Capsule()`, `.onTapGesture`, `.shadow(`, `ARColor.` and fails if a file gains hits (baseline `scripts/native-baseline.txt` has only `Features/Chat/Composer.swift:1`). Use `.clipShape(.rect(cornerRadius:))` (as `DecisionThumbnail` does), not the banned patterns.
- Existing UI tests that must stay valid: `UITests/PhotoDecisionTests.swift:40` (`app.buttons["Camera"].isEnabled` is false on the Simulator), `UITests/ChromeTests.swift:100` and `UITests/ScreenshotTests.swift:300` (`composer.add-camera` exists). No test references `decisions-camera-preview` or `decisions-shutter` (checked with grep).

## Commands you will need

No local Xcode for agents; CI is the gate (AGENTS.md "Hard rules"). Do not run `xcodebuild`, `swift build`, `node`, `bun` or docker.

| Purpose | Command | Expected on success |
|---|---|---|
| Custom-UI count | `scripts/native-ratchet.sh` | exit 0, "custom-UI hits: N (baseline N)" |
| Source rules | `scripts/source-check.sh` | exit 0 |
| Secrets | `gitleaks git .` (only if installed) | no leaks |
| Push | `git pull --rebase origin main && git push origin HEAD:main` | accepted |
| CI status | `gh run list --workflow CI --branch main -L 1` | latest run for your commit, status completed / success |
| CI failure | `gh run view <id> --log-failed` | read and fix, new commit |
| UI evidence | `gh workflow run verify-ui.yml --ref main -f journeys=composer -f flows=PhotoDecisionTests,ChromeTests` | run finishes, `verify-evidence` artifact exists (see `.claude/skills/verify-anyrouter-ios/SKILL.md`); one run at a time, main only |

## Scope

**In scope**:
- `Features/Camera/CameraLogic.swift` (create)
- `Features/Camera/CameraController.swift` (create: protocol and the AVFoundation implementation)
- `Features/Camera/CameraCaptureModel.swift` (create: the observable driver, gated by the `*Model.swift` glob)
- `Features/Camera/CameraCaptureView.swift` (create: view, preview host, thumbnail)
- `Tests/Features/CameraLogicTests.swift`, `Tests/Features/CameraCaptureModelTests.swift`, `Tests/Features/CameraTestSupport.swift` (create)
- `Features/Chat/Composer.swift`, `Features/Decisions/DecisionPhotoSection.swift` (migrate callers)
- `Features/Decisions/DecisionCameraView.swift` (delete), `Features/Attachments/AttachmentViews.swift` (delete `CameraPicker` only)
- `UITests/PhotoDecisionTests.swift`, `UITests/ChromeTests.swift` (small assertions)
- `scripts/native-baseline.txt` (only if `native-ratchet.sh` reports fewer hits)
- `PLAN.md` (state text, device checklist line)

**Out of scope** (do NOT touch):
- `Features/Extract/DocumentScanner.swift` and `ExtractScreen.swift` — VisionKit page scanning stays as is.
- `project.yml` — folders are globbed; the usage string already exists. Do not rename its text.
- The OCR app itself (plan 002).
- `Features/Attachments/AttachmentIngest.swift` and `DecisionsStore.swift` — they already re-encode and cap photos; reuse them.

## Git workflow

Trunk-based (AGENTS.md "Workflow"): work on `main` in your own worktree/clone, `git pull --rebase origin main`, commit locally per step, push with `git push origin HEAD:main`. Do not open a PR. Messages are `type(scope): subject`, simple English, scope `ui` (or `core`/`docs`), for example `feat(ui): add one shared camera screen`. End every message with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never force-push. Never push code you have not checked by eye for types: a red main blocks every lane. Never name the reference app or its publisher (CI gitleaks bans it).

## Steps

### Step 1: Add `CameraLogic` (pure rules)

Create `Features/Camera/CameraLogic.swift`. No `AVFoundation` import. Target shape:
```swift
import Foundation

/// What the camera screen may do, from what the system says. The controller maps AVFoundation onto these.
enum CameraAuthorization: Equatable { case notDetermined, authorized, denied, restricted }
enum CameraPermission: Equatable { case notDetermined, authorized, denied, restricted, unavailable }

/// One photo taken in this visit.
struct CameraShot: Identifiable, Equatable { let id: UUID; let data: Data }

enum CameraLogic {
    /// No camera wins over any permission: a Simulator or an iPad without one cannot be fixed in Settings.
    static func permission(_ authorization: CameraAuthorization, hasCamera: Bool) -> CameraPermission
    static func canTakePhoto(permission: CameraPermission, shots: Int, limit: Int, isCapturing: Bool) -> Bool
    /// Appends while shots.count < limit. Returns the new list, unchanged when full.
    static func adding(_ data: Data, to shots: [CameraShot], limit: Int, id: UUID) -> [CameraShot]
    /// Retake: dropping a shot frees its slot.
    static func removing(_ id: UUID, from shots: [CameraShot]) -> [CameraShot]
    static func useTitle(count: Int) -> String          // "Use 1 photo", "Use 3 photos", "Use photos" at 0
    static func message(for permission: CameraPermission) -> String?   // nil when authorized or notDetermined
    static func captureFailedText: String               // "The photo could not be taken. Try again."
    static func startFailedText: String                 // "The camera could not start. Close it and try again."
}
```
Message copy (simple English): denied "Camera access is off. Allow it in Settings to take photos."; restricted "The camera is restricted on this device."; unavailable "This device has no camera. Add a photo instead." `id` is a parameter so tests stay deterministic.

**Verify**: `scripts/source-check.sh` → exit 0.

### Step 2: Add the controller protocol and the AVFoundation implementation

Create `Features/Camera/CameraController.swift` (`@preconcurrency import AVFoundation`, as the old file did). Target shape:
```swift
@MainActor
protocol CameraController: AnyObject {
    var hasCamera: Bool { get }
    var authorization: CameraAuthorization { get }
    var hasFlash: Bool { get }
    var previewSession: AVCaptureSession? { get }   // nil in the fake
    func requestAccess() async -> Bool
    func start() async throws          // idempotent: configure once, then (re)start running
    func stop() async
    func flip() async throws           // back <-> front; no-op when only one camera
    func capture(flash: Bool) async throws -> Data   // JPEG bytes
    func bindPreview(_ layer: AVCaptureVideoPreviewLayer)   // creates the rotation coordinator
}
enum CameraFailure: Error, Equatable { case noCamera, cannotConfigure, captureFailed }
```
`final class AVCameraController: NSObject, CameraController` rules:
- `static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }` — the entry points use this instead of `CameraPicker.isAvailable`.
- `authorization` maps `AVCaptureDevice.authorizationStatus(for: .video)` one-to-one onto `CameraAuthorization`.
- `start()` is idempotent: a private `configured` flag guards `beginConfiguration/addInput/addOutput/commitConfiguration` so a second call only restarts the session. Throw `cannotConfigure` when `canAddInput/canAddOutput` fails. Preset `.photo`. `session.startRunning()` and `stopRunning()` run off the main actor (`Task.detached` as the old code did, or one serial `DispatchQueue`); never block the main thread.
- Orientation: iOS 26 is the minimum, so use `AVCaptureDevice.RotationCoordinator(device:previewLayer:)` without availability checks. Keep it in a property, recreate it after `flip()`. Before capture set `photoOutput.connection(with: .video)?.videoRotationAngle = coordinator.videoRotationAngleForHorizonLevelCapture`; the preview layer connection uses `videoRotationAngleForHorizonLevelPreview` (update it from a KVO observation or in `bindPreview` and after flip).
- `capture(flash:)`: build `AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])` (Decisions accepts only PNG, JPEG, WebP; `DecisionsLogic.imageMediaTypes`), set `flashMode = flash && hasFlash ? .on : .off`, bridge the delegate with a `CheckedContinuation` in a small private `NSObject` delegate class held strongly until it fires. On `error != nil` or nil `fileDataRepresentation()` throw `captureFailed`. Never return silently.
- `flip()`: swap the `AVCaptureDeviceInput` inside `beginConfiguration/commitConfiguration` (back `.builtInWideAngleCamera` at `.back`, front at `.front`).

**Verify**: `scripts/source-check.sh` → exit 0. (The compile happens in CI at step 8.)

### Step 3: Add `CameraCaptureModel` (the driver, gated at 100%)

Create `Features/Camera/CameraCaptureModel.swift`: `@MainActor @Observable final class CameraCaptureModel`, init `(controller: any CameraController, limit: Int, makeID: @escaping () -> UUID = UUID.init)` (a default argument is not a `?? fallback` line; keep it that way). State: `permission: CameraPermission`, `shots: [CameraShot]`, `isCapturing`, `flashOn`, `errorText: String?`. Methods:
- `func open() async`: `permission = CameraLogic.permission(controller.authorization, hasCamera: controller.hasCamera)`; if `.notDetermined`, `_ = await controller.requestAccess()` and recompute; if `.authorized`, `do { try await controller.start() } catch { errorText = CameraLogic.startFailedText }`. Safe to call twice (re-run on scene return from Settings).
- `func takePhoto() async`: guard `CameraLogic.canTakePhoto`; set `isCapturing`, `defer` reset; `do { shots = CameraLogic.adding(try await controller.capture(flash: flashOn), to: shots, limit: limit, id: makeID()); errorText = nil } catch { errorText = CameraLogic.captureFailedText }`.
- `toggleFlash()` (ignored when `!controller.hasFlash`), `flip() async` (error to `errorText`), `remove(_ id:)`, `close() async` (calls `controller.stop()`), and a computed `photos: [Data]` (`shots.map(\.data)`).

**Verify**: `scripts/source-check.sh` → exit 0.

### Step 4: Add the full-screen view

Create `Features/Camera/CameraCaptureView.swift`. Public surface:
```swift
struct CameraCaptureView: View {
    let limit: Int
    var onFinish: ([Data]) -> Void   // called once with every kept photo, then the view dismisses itself
    init(limit: Int, controller: any CameraController = AVCameraController(), onFinish: @escaping ([Data]) -> Void)
}
```
Layout (one comment on the preview host: "SwiftUI has no camera preview, so this is a small UIKit layer host"; the old `Host: UIView` with `layerClass = AVCaptureVideoPreviewLayer.self` moves here, calls `controller.bindPreview` in `makeUIView`):
- `NavigationStack` with a black preview filling the safe area, `.toolbar`: `ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss } }`, `ToolbarItem(placement: .confirmationAction) { Button(CameraLogic.useTitle(count:), role: .confirm) { finish } .disabled(model.shots.isEmpty) }`, and `ToolbarItemGroup(placement: .bottomBar)` with flash `Toggle` (`Label("Flash", systemImage: model.flashOn ? "bolt.fill" : "bolt.slash")`, hidden when `!hasFlash`), the shutter `Button { Task { await model.takePhoto() } } label: { Label("Take photo", systemImage: "circle.inset.filled").font(.largeTitle) }` with `.buttonStyle(.glass)` (a custom floating control, so `.glassEffect`-family styling is allowed; say so in a one-line comment), and flip `Button("Flip camera", systemImage: "arrow.triangle.2.circlepath.camera")`. Icon-only via `.labelStyle(.iconOnly)`; every control ≥ 44x44pt (`.frame(minWidth: 44, minHeight: 44)` only if the system size is smaller).
- Thumbnail strip above the bottom bar: horizontal `ScrollView` of `CameraShotThumbnail` (copy the structure of `DecisionThumbnail` in `DecisionPhotoSection.swift:93-122`: 88pt square, `.clipShape(.rect(cornerRadius: 10))`, "Remove photo" button with `minWidth/minHeight: 44`, `byPreparingThumbnail`). Do not make `DecisionThumbnail` non-private; the Camera folder keeps its own small copy and `DecisionPhotoSection` keeps its own.
- Error line (`model.errorText`) as a `Text` with `.font(.footnote)` and `.accessibilityIdentifier("camera.error")`, `.accessibilityAddTraits` not needed.
- Denied/restricted/unavailable: replace the preview with `ContentUnavailableView` (system) using `CameraLogic.message(for:)`, symbol `camera.badge.ellipsis`. Only for `.denied` add `Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)` — `openSettingsURLString` is a constant, so the force unwrap is safe; if it trips a lint rule use `if let` in a tiny helper in the view file. After the app returns from Settings (`@Environment(\.scenePhase)` → `.active`) call `model.open()` again.
- Identifiers: `camera.preview`, `camera.shutter`, `camera.flash`, `camera.flip`, `camera.use`, `camera.denied`, `camera.settings`, `camera.unavailable`.
- Lifecycle: `.task { await model.open() }`, `.onDisappear { Task { await model.close() } }`. `finish` calls `onFinish(model.photos)` then `dismiss()`.

**Verify**: `scripts/native-ratchet.sh` → exit 0 and no hits for the new files; `scripts/source-check.sh` → exit 0.

### Step 5: Migrate the composer

In `Features/Chat/Composer.swift` replace the cover at 217-222 with:
```swift
.fullScreenCover(isPresented: $showsCamera) {
    CameraCaptureView(limit: max(1, AttachmentLogic.maxPerMessage - model.pending.count)) { photos in
        let images = photos.enumerated().map { (data: $0.element, filename: "Photo \($0.offset + 1).jpg") }
        if readsText { model.readText(from: photos) } else { model.attachImages(images) }
        readsText = false
    }
}
```
(drop `.ignoresSafeArea()`; the view owns its layout). Replace both `CameraPicker.isAvailable` with `AVCameraController.isAvailable` (add `import AVFoundation` only if the file does not compile without it; the static is on your own type, so it should not need it). Keep ids `composer.add-camera` and `composer.read-camera`.

**Verify**: `grep -n "CameraPicker" Features/Chat/Composer.swift` → no output.

### Step 6: Migrate Decisions

In `Features/Decisions/DecisionPhotoSection.swift`: delete the inline `if showsCamera { DecisionCameraPanel ... }` block. On the Menu (or the `Section`) add
```swift
.fullScreenCover(isPresented: $showsCamera) {
    CameraCaptureView(limit: max(1, DecisionsLogic.maxImages - store.images.count)) { photos in
        Task { await store.addImages(photos) }
    }
}
```
and change `cameraButton` to `.disabled(!AVCameraController.isAvailable)`. The `photoFirst` ordering of the menu stays.

**Verify**: `grep -rn "DecisionCameraPanel\|CameraPicker" Features | grep -v "Features/Decisions/DecisionCameraView.swift\|Features/Attachments/AttachmentViews.swift"` → no output.

### Step 7: Delete the old cameras

- `git rm Features/Decisions/DecisionCameraView.swift`.
- In `Features/Attachments/AttachmentViews.swift` delete the `CameraPicker` struct and its doc comment (lines 143-178 as of 47c564b). Keep every other type. If `UIKit`/`import` lines become unused only because of this removal, remove them; otherwise leave them.

**Verify**: `grep -rn "CameraPicker\|DecisionCamera\|decisions-shutter\|decisions-camera-preview" Features Tests UITests App` → no output.

### Step 8: Tests, then push and read CI

Write the tests in "Test plan" below, then run `scripts/source-check.sh` and `scripts/native-ratchet.sh` (if it says fewer hits than baseline run `scripts/native-ratchet.sh --update` and include the file). Commit in logical commits (logic+tests, controller+model+view, migration+deletion, UI test tweaks), `git pull --rebase origin main`, push to `main`.

**Verify**: `gh run list --workflow CI --branch main -L 1` then `gh run watch <id> --exit-status` → success. On failure read `gh run view <id> --log-failed` and fix with a new commit; a Swift 6 isolation error on `AVCaptureSession` is expected-prone, fix it with `@preconcurrency import AVFoundation`, a `nonisolated` delegate and `sending`/`Task { @MainActor }` hops, not with `@unchecked Sendable` on the controller.

### Step 9: Update PLAN.md

In `PLAN.md` "What the app does today" (line 174, the Apps paragraph says "a live camera"): say that the composer, Decisions and the OCR app share one full-screen live camera (several photos per visit, flash, flip, Open Settings when denied), and that Extract still uses the system document scanner for page scans. Add one line to the device-only checklist in "Open work" (`F1 Device smoke on iPhone and iPad` is the right neighbour; append "camera: allow, deny then Open Settings and return, flash, flip, rotate to landscape, 4 shots then Use, composer and Decisions"). Do not add status log text. Commit with `[skip ci]` in the message.

**Verify**: `grep -n "CameraPicker\|DecisionCamera" PLAN.md docs` → only `docs/research/agent-v2.md` history lines (leave them; they are dated research notes).

## Test plan

Pattern to copy: `Tests/Features/DecisionsLogicTests.swift` (Swift Testing, `struct ...Tests`, `@Test func`, `#expect`, `@testable import AnyRouter`). For the model tests also read `Tests/Features/FeatureTestSupport.swift` for how fakes are shaped. Test names say why (intent), not what.

- `Tests/Features/CameraLogicTests.swift`: no camera beats every authorization (Simulator cannot be fixed in Settings); each authorization maps to its permission; `canTakePhoto` false when not authorized, when at limit, while capturing, true otherwise; `adding` stops at the limit and keeps the list unchanged; `removing` frees a slot (take, remove, take again fits); `removing` an unknown id is a no-op; `useTitle` for 0, 1, 3; every `message(for:)` case (nil for authorized and notDetermined, text otherwise).
- `Tests/Features/CameraTestSupport.swift`: `FakeCameraController: CameraController` with settable `authorization`, `hasCamera`, `hasFlash`, a queue of capture results (Data or Error), counters for `start`, `stop`, `requestAccess`, the last `flash` argument, `previewSession = nil`, empty `bindPreview`. Unique file and type names (`source-check.sh`).
- `Tests/Features/CameraCaptureModelTests.swift`: notDetermined asks once, then starts when granted and stays denied (no start call) when refused; `open()` twice calls the controller consistently (the old class failed on the second start); start failure sets `errorText` and does not crash; capture success appends and clears an old error; capture failure sets `captureFailedText` and keeps earlier shots (the old code dropped it silently); taking is refused at the limit and while a capture is in flight; flash passes through to `capture(flash:)` and the toggle is ignored without a flash; `flip` failure surfaces; `close` stops the controller; `photos` preserves order.
- `UITests/PhotoDecisionTests.swift` already asserts `Camera` is disabled in the Simulator (line 40); keep it. In `UITests/ChromeTests.swift` test `testPresetsAndAttachmentsLiveInThePlusMenu` add `XCTAssertFalse(app.buttons["composer.add-camera"].isEnabled, "the Simulator has no camera")` after line 100. The full-screen view cannot open on the CI Simulator (no camera); its denied state and AVFoundation code are device-checked by the PLAN.md line from step 9.
- Verification: CI `unit` job passes, `scripts/coverage-gate.sh` step passes with `CameraLogic.swift` and `CameraCaptureModel.swift` at 100% (do not add them to `scripts/coverage-exclusions.txt`; if a line is unreachable, rewrite it, as AGENTS.md says). Then once: `gh workflow run verify-ui.yml --ref main -f journeys=composer -f flows=PhotoDecisionTests,ChromeTests` → both classes pass.

## Done criteria

ALL must hold:

- [ ] Latest `main` CI run containing the work is green (build, unit tests, coverage gate, UI tests)
- [ ] `grep -rn "CameraPicker\|DecisionCamera\|decisions-shutter\|decisions-camera-preview" Features Tests UITests App` returns no matches
- [ ] `Features/Camera/` holds `CameraLogic.swift`, `CameraController.swift`, `CameraCaptureModel.swift`, `CameraCaptureView.swift`; `Features/Decisions/DecisionCameraView.swift` is gone
- [ ] `Features/Extract/DocumentScanner.swift` and `project.yml` are unmodified (`git diff 47c564b..HEAD --stat -- Features/Extract/DocumentScanner.swift project.yml` empty)
- [ ] `scripts/native-ratchet.sh` and `scripts/source-check.sh` exit 0
- [ ] `PLAN.md` state text updated and the device-checklist line added
- [ ] `plans/README.md` status row updated (unless the reviewer maintains it)
- [ ] Your report says plainly that local builds and tests were skipped, and that the live camera was not run on a device

## STOP conditions

Stop and report back (do not improvise) if:

- The code at the locations in "Current state" does not match the excerpts.
- `AVCaptureDevice.RotationCoordinator` or `videoRotationAngle` does not compile against the CI Xcode, or the same Swift 6 isolation error survives two fix attempts.
- A step needs a change to `project.yml`, `DocumentScanner.swift`, `DecisionsStore.swift` or `AttachmentIngest.swift`.
- `coverage-gate.sh` wants `CameraCaptureModel.swift` excluded. Do not edit the exclusion list; rewrite the code or tell the manager.
- Main CI was already red before your first push (it is not yours to hide behind; report it).
- The word list banned by gitleaks (the reference app, its publisher) would appear in anything you write.

## Maintenance notes

- Plan 002 (OCR app) should use `CameraCaptureView(limit:)` for single-page photos and keep `DocumentScanner` for multi-page scans. If it needs a different shutter (for example auto-capture), add a parameter; do not fork the view.
- `NSCameraUsageDescription` (project.yml:77) still says "attach a photo to a message". Decisions and OCR use the camera too; plan the wording change with whoever owns `project.yml` (lane A).
- A reviewer should check: no `session.startRunning()` on the main thread; `start()` called twice is harmless; the capture delegate is retained until it fires; the rotation coordinator is rebuilt after `flip()`; every error reaches `errorText`; Dynamic Type at the largest size does not clip the toolbar titles; VoiceOver reads "Take photo", "Flip camera", "Use 2 photos".
- Deferred on purpose: tap-to-focus, zoom, HEIC/Live Photo capture, video and frame sampling (R4 in PLAN.md). Add them only with a task.

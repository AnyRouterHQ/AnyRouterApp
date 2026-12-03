import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct CameraCaptureModelTests {
    private func make(limit: Int = 4, _ setup: (FakeCameraController) -> Void = { _ in }) -> (CameraCaptureModel, FakeCameraController) {
        let fake = FakeCameraController()
        setup(fake)
        return (CameraCaptureModel(controller: fake, limit: limit), fake)
    }

    @Test func accessIsAskedOnceAndTheCameraStartsWhenGranted() async {
        let (model, fake) = make { $0.authorization = .notDetermined }
        await model.open()
        #expect(fake.requestCount == 1)
        #expect(fake.startCount == 1)
        #expect(model.permission == .authorized)
        #expect(model.hasFlash)
    }

    @Test func aRefusedPromptNeverStartsTheCamera() async {
        let (model, fake) = make { $0.authorization = .notDetermined; $0.grantsAccess = false }
        await model.open()
        #expect(model.permission == .denied)
        #expect(fake.startCount == 0)
    }

    @Test func aDeviceWithoutACameraIsUnavailableAndAsksNothing() async {
        let (model, fake) = make { $0.hasCamera = false; $0.authorization = .notDetermined }
        await model.open()
        #expect(model.permission == .unavailable)
        #expect(fake.requestCount == 0)
        #expect(fake.startCount == 0)
    }

    @Test func openingTwiceStartsAgainWithoutBreaking() async {
        let (model, fake) = make()
        await model.open()
        await model.open()
        #expect(fake.startCount == 2)
        #expect(model.errorText == nil)
    }

    @Test func aStartFailureIsShownNotSwallowed() async {
        let (model, _) = make { $0.startError = CameraFailure.cannotConfigure }
        await model.open()
        #expect(model.errorText == CameraLogic.startFailedText)
    }

    @Test func aTakenPhotoIsKeptAndClearsAnOldError() async {
        let id = UUID()
        let fake = FakeCameraController()
        fake.results = [.success(Data([1]))]
        let model = CameraCaptureModel(controller: fake, limit: 4, makeID: { id })
        await model.open()
        await model.takePhoto()
        #expect(model.shots == [CameraShot(id: id, data: Data([1]))])
        #expect(model.photos == [Data([1])])
        #expect(model.errorText == nil)
        #expect(!model.isCapturing)
    }

    @Test func aFailedCaptureIsShownAndKeepsEarlierShots() async {
        let (model, fake) = make { $0.results = [.success(Data([1]))] }
        await model.open()
        await model.takePhoto()
        await model.takePhoto()
        #expect(model.errorText == CameraLogic.captureFailedText)
        #expect(model.photos == [Data([1])])
        fake.results = [.success(Data([2]))]
        await model.takePhoto()
        #expect(model.errorText == nil)
        #expect(model.photos == [Data([1]), Data([2])])
    }

    @Test func theLimitRefusesTheNextShot() async {
        let (model, fake) = make(limit: 1) { $0.results = [.success(Data([1])), .success(Data([2]))] }
        await model.open()
        await model.takePhoto()
        #expect(!model.canTake)
        await model.takePhoto()
        #expect(model.photos == [Data([1])])
        #expect(fake.results.count == 1, "the second capture never ran")
    }

    @Test func noShotIsTakenBeforeAccessIsGranted() async {
        let (model, fake) = make { $0.authorization = .denied; $0.results = [.success(Data([1]))] }
        await model.open()
        await model.takePhoto()
        #expect(model.photos.isEmpty)
        #expect(fake.lastFlash == nil)
    }

    @Test func aSecondTapWhileTheFirstPhotoIsInFlightIsIgnored() async {
        let (model, fake) = make { $0.holdsCapture = true; $0.results = [.success(Data([1])), .success(Data([2]))] }
        await model.open()
        let first = Task { await model.takePhoto() }
        while !fake.isWaiting { await Task.yield() }
        #expect(model.isCapturing)
        await model.takePhoto()
        fake.release()
        await first.value
        #expect(model.photos == [Data([1])])
    }

    @Test func flashReachesTheCaptureAndTogglesOnlyWhenTheCameraHasOne() async {
        let (model, fake) = make { $0.results = [.success(Data([1]))] }
        await model.open()
        model.toggleFlash()
        #expect(model.flashOn)
        await model.takePhoto()
        #expect(fake.lastFlash == true)

        let (plain, _) = make { $0.hasFlash = false }
        await plain.open()
        plain.toggleFlash()
        #expect(!plain.flashOn)
    }

    @Test func flippingToACameraWithoutFlashSwitchesFlashOff() async {
        let (model, fake) = make()
        await model.open()
        model.toggleFlash()
        await model.flip()
        #expect(fake.flipCount == 1)
        #expect(!model.hasFlash)
        #expect(!model.flashOn)
    }

    @Test func aFlipFailureIsShown() async {
        let (model, _) = make { $0.flipError = CameraFailure.cannotConfigure }
        await model.open()
        await model.flip()
        #expect(model.errorText == CameraLogic.flipFailedText)
    }

    @Test func removingAShotFreesItsSlot() async {
        let (model, _) = make(limit: 1) { $0.results = [.success(Data([1])), .success(Data([2]))] }
        await model.open()
        await model.takePhoto()
        model.remove(model.shots[0].id)
        #expect(model.canTake)
        await model.takePhoto()
        #expect(model.photos == [Data([2])])
    }

    @Test func closingStopsTheCamera() async {
        let (model, fake) = make()
        await model.close()
        #expect(fake.stopCount == 1)
    }
}

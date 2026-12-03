import Foundation
import Testing
@testable import AnyRouter

struct CameraLogicTests {
    private func shot(_ n: UInt8) -> CameraShot { CameraShot(id: UUID(), data: Data([n])) }

    @Test func theShutterNeedsAccessRoomAndNoShotInFlight() {
        #expect(CameraLogic.canTakePhoto(permission: .authorized, shots: 0, limit: 4, isCapturing: false))
        #expect(!CameraLogic.canTakePhoto(permission: .denied, shots: 0, limit: 4, isCapturing: false))
        #expect(!CameraLogic.canTakePhoto(permission: .notDetermined, shots: 0, limit: 4, isCapturing: false))
        #expect(!CameraLogic.canTakePhoto(permission: .authorized, shots: 4, limit: 4, isCapturing: false))
        #expect(!CameraLogic.canTakePhoto(permission: .authorized, shots: 1, limit: 4, isCapturing: true))
    }

    @Test func shotsStopAtTheLimitSoTheMessageCapHolds() {
        var shots: [CameraShot] = []
        for n in 0..<3 { shots = CameraLogic.adding(Data([UInt8(n)]), to: shots, limit: 2, id: UUID()) }
        #expect(shots.map(\.data) == [Data([0]), Data([1])])
    }

    @Test func removingAShotFreesItsSlotForARetake() {
        let first = shot(1), second = shot(2)
        var shots = CameraLogic.removing(first.id, from: [first, second])
        #expect(shots == [second])
        shots = CameraLogic.adding(Data([3]), to: shots, limit: 2, id: UUID())
        #expect(shots.count == 2)
    }

    @Test func removingAnUnknownShotChangesNothing() {
        let kept = [shot(1)]
        #expect(CameraLogic.removing(UUID(), from: kept) == kept)
    }

    @Test func theUseButtonCountsThePhotos() {
        #expect(CameraLogic.useTitle(count: 0) == "Use photos")
        #expect(CameraLogic.useTitle(count: 1) == "Use 1 photo")
        #expect(CameraLogic.useTitle(count: 3) == "Use 3 photos")
    }

    @Test func onlyAScreenThatCannotShootExplainsWhy() {
        #expect(CameraLogic.message(for: .authorized) == nil)
        #expect(CameraLogic.message(for: .notDetermined) == nil)
        #expect(CameraLogic.message(for: .denied)?.contains("Settings") == true)
        #expect(CameraLogic.message(for: .restricted)?.contains("restricted") == true)
        #expect(CameraLogic.message(for: .unavailable)?.contains("no camera") == true)
    }

    // MARK: Page scan

    private func page(x: Double = 0.2, y: Double = 0.2, side: Double = 0.6) -> CameraPage {
        CameraPage(
            topLeft: CGPoint(x: x, y: y), topRight: CGPoint(x: x + side, y: y),
            bottomRight: CGPoint(x: x + side, y: y + side), bottomLeft: CGPoint(x: x, y: y + side))
    }

    @Test func aPageHasAnAreaAndAMoveIsItsFarthestCorner() {
        #expect(abs(CameraLogic.area(of: page(side: 0.5)) - 0.25) < 0.0001)
        var moved = page()
        moved.bottomRight.x += 0.03
        moved.topLeft.y += 0.04
        #expect(abs(CameraLogic.drift(from: page(), to: moved) - 0.04) < 0.0001)
        #expect(CameraLogic.drift(from: page(), to: page()) == 0)
        #expect(page().corners.count == 4)
    }

    /// The rule of the automatic photo: a page at rest for a second is taken once, and a moving page never is.
    @Test func aPageHeldStillForASecondIsPhotographedOnce() {
        var state = PageSteadiness()
        var step = CameraLogic.steadiness(state, seeing: page(), at: 10)
        #expect(!step.capture && step.state == PageSteadiness(anchor: page(), since: 10), "the clock starts on the first sighting")
        state = step.state
        step = CameraLogic.steadiness(state, seeing: page(x: 0.21), at: 10.5)
        #expect(!step.capture && step.state == state, "a hand's small shake keeps the clock running")
        step = CameraLogic.steadiness(state, seeing: page(x: 0.21), at: 11)
        #expect(step.capture && step.state == PageSteadiness(), "taken, and the next photo needs a new rest")
    }

    @Test func aPageThatMovesIsLostOrIsTooSmallStartsTheClockAgain() {
        let resting = PageSteadiness(anchor: page(), since: 10)
        let moved = CameraLogic.steadiness(resting, seeing: page(x: 0.3), at: 10.9)
        #expect(!moved.capture && moved.state == PageSteadiness(anchor: page(x: 0.3), since: 10.9))
        let lost = CameraLogic.steadiness(resting, seeing: nil, at: 12)
        #expect(!lost.capture && lost.state == PageSteadiness())
        let far = CameraLogic.steadiness(resting, seeing: page(side: 0.2), at: 12)
        #expect(!far.capture && far.state == PageSteadiness(), "a page too far away to read is not a page")
        #expect(CameraLogic.steadySeconds == 1 && !CameraLogic.pageHint.isEmpty && CameraLogic.pageReadInterval < 0.5)
    }
}

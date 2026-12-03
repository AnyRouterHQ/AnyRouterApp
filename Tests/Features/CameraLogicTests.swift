import Foundation
import Testing
@testable import AnyRouter

struct CameraLogicTests {
    private func shot(_ n: UInt8) -> CameraShot { CameraShot(id: UUID(), data: Data([n])) }

    @Test func noCameraBeatsEveryAuthorizationBecauseSettingsCannotFixIt() {
        for authorization in [CameraAuthorization.notDetermined, .authorized, .denied, .restricted] {
            #expect(CameraLogic.permission(authorization, hasCamera: false) == .unavailable)
        }
    }

    @Test func eachAuthorizationKeepsItsMeaningWhenThereIsACamera() {
        #expect(CameraLogic.permission(.notDetermined, hasCamera: true) == .notDetermined)
        #expect(CameraLogic.permission(.authorized, hasCamera: true) == .authorized)
        #expect(CameraLogic.permission(.denied, hasCamera: true) == .denied)
        #expect(CameraLogic.permission(.restricted, hasCamera: true) == .restricted)
    }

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
}

import Foundation
@testable import AnyRouter

/// What iOS says about each kind, and how often the app asked it.
final class FakeDeviceSystem: DevicePermissionSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var current: DevicePermission.Status
    private let answer: DevicePermission.Status
    private var reads = 0
    private var asked = 0

    init(_ status: DevicePermission.Status, answers: DevicePermission.Status = .granted) {
        current = status
        answer = answers
    }

    var statusReads: Int { lock.withLock { reads } }
    var requests: Int { lock.withLock { asked } }

    func status(of permission: DevicePermission) -> DevicePermission.Status {
        lock.withLock {
            reads += 1
            return current
        }
    }

    func request(_ permission: DevicePermission) async -> DevicePermission.Status {
        lock.withLock {
            asked += 1
            current = answer
            return answer
        }
    }
}

/// The inline card: answers after `delay`, and only once `open` is set when it waits for the test.
final class FakeCard: ToolApproving, @unchecked Sendable {
    private let lock = NSLock()
    private let decision: ToolDecision
    private let delay: Double
    private var shown: [ToolApprovalRequest] = []
    private var isOpen: Bool

    init(_ decision: ToolDecision, delay: Double = 0, waits: Bool = false) {
        self.decision = decision
        self.delay = delay
        isOpen = !waits
    }

    var requests: [ToolApprovalRequest] { lock.withLock { shown } }
    func open() { lock.withLock { isOpen = true } }

    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        lock.withLock { shown.append(request) }
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        while !lock.withLock({ isOpen }) { try? await Task.sleep(for: .milliseconds(5)) }
        return decision
    }
}

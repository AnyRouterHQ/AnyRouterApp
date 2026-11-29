import Foundation
import Testing
@testable import AnyRouter

/// What iOS says about each kind, and how often the app asked it.
private final class FakeDeviceSystem: DevicePermissionSystem, @unchecked Sendable {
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
private final class FakeCard: ToolApproving, @unchecked Sendable {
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

/// A tool that reads the calendar and counts its runs.
private final class CalendarTool: BuiltInTool, @unchecked Sendable {
    let name = "read_calendar", title = "Calendar", summary = "", description = "", schema: JSONSchema = "{}"
    let permission: DevicePermission? = .calendar
    private let lock = NSLock()
    private var count = 0
    var runs: Int { lock.withLock { count } }

    func run(_ arguments: JSONValue) async throws -> String {
        lock.withLock { count += 1 }
        return "2 events today"
    }
}

/// Device tools D1: a tool that needs device access asks for it before its deadline, once per round, and a refusal is
/// a sentence the model reads with a way to Settings for the user.
struct DevicePermissionHostTests {
    private func call(_ id: String = "c1") -> ToolCall { ToolCall(id: id, name: "read_calendar", argumentsJSON: "{}") }

    private func host(_ tool: CalendarTool, system: FakeDeviceSystem?, card: FakeCard?, timeout: Double = 5) -> AgentToolHost {
        AgentToolHost(
            builtIns: [tool], search: nil, mcp: nil, builtInTimeout: timeout, approver: card,
            permissions: system.map { DevicePermissionBroker(system: $0) })
    }

    /// The scaled form of "a 25 s prompt under the 20 s deadline": the card takes three times the tool's deadline.
    @Test func theTimeOnTheCardDoesNotCountAgainstTheDeadline() async {
        let tool = CalendarTool()
        let card = FakeCard(.allowOnce, delay: 1.5)
        let result = await host(tool, system: FakeDeviceSystem(.notDetermined), card: card, timeout: 0.5).execute(call())
        #expect(result == ToolResult(callID: "c1", name: "read_calendar", text: "2 events today", isError: false))
        #expect(tool.runs == 1)
    }

    @Test func accessTurnedOffIsASentenceAndAWayToSettings() async {
        for status in [DevicePermission.Status.denied, .restricted] {
            let tool = CalendarTool()
            let system = FakeDeviceSystem(status)
            let card = FakeCard(.allowOnce)
            let result = await host(tool, system: system, card: card).execute(call())
            #expect(result.isError)
            #expect(result.text == "AnyRouter is not allowed to use your calendar. The user can change this in Settings.")
            #expect(result.display == .openSettings)
            #expect(card.requests.isEmpty && system.requests == 0 && tool.runs == 0, "iOS already answered")
        }
    }

    @Test func allowOnTheCardAsksTheSystemAndTheToolRuns() async throws {
        let tool = CalendarTool()
        let system = FakeDeviceSystem(.notDetermined)
        let card = FakeCard(.allowOnce)
        let result = await host(tool, system: system, card: card).execute(call())
        #expect(!result.isError && result.text == "2 events today")
        #expect(system.requests == 1)
        let request = try #require(card.requests.first)
        #expect(request.reason == "AnyRouter wants to use your calendar to answer this.")
        #expect(request.serverName == "This device" && !request.canRemember && request.call == call())

        let again = await host(tool, system: system, card: card).execute(call("c2"))
        #expect(!again.isError)
        #expect(card.requests.count == 1 && system.requests == 1, "iOS remembers the answer, so nothing asks again")
    }

    @Test func dontAllowOnTheCardNeverReachesTheSystem() async {
        let tool = CalendarTool()
        let system = FakeDeviceSystem(.notDetermined)
        let result = await host(tool, system: system, card: FakeCard(.deny)).execute(call())
        #expect(result == ToolResult(callID: "c1", name: "read_calendar", text: ToolResult.deniedText, isError: true))
        #expect(system.requests == 0 && tool.runs == 0)
    }

    @Test func aSystemNoAfterAllowIsTheSentenceToo() async {
        let tool = CalendarTool()
        let result = await host(tool, system: FakeDeviceSystem(.notDetermined, answers: .denied), card: FakeCard(.allowOnce)).execute(call())
        #expect(result.display == .openSettings && result.isError && tool.runs == 0)
    }

    @Test func twoCallsOfOneRoundAskOnce() async {
        let tool = CalendarTool()
        let system = FakeDeviceSystem(.notDetermined)
        let card = FakeCard(.allowOnce, waits: true)
        let host = host(tool, system: system, card: card)
        let first = call("c1"), second = call("c2")
        async let one = host.execute(first)
        async let two = host.execute(second)
        // Both calls reached the broker while the card is still up.
        for _ in 0..<1000 where system.statusReads < 2 { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(system.statusReads == 2)
        card.open()
        let results = await [one, two]
        #expect(results.allSatisfy { !$0.isError })
        #expect(card.requests.count == 1 && system.requests == 1)
        #expect(tool.runs == 2)
    }

    @Test func withoutABrokerOrACardTheToolIsRefused() async {
        let tool = CalendarTool()
        let noBroker = await host(tool, system: nil, card: FakeCard(.allowOnce)).execute(call())
        #expect(noBroker.text == ToolResult.deniedText)
        let system = FakeDeviceSystem(.notDetermined)
        let noCard = await host(tool, system: system, card: nil).execute(call())
        #expect(noCard.text == ToolResult.deniedText && system.requests == 0 && tool.runs == 0)
    }
}

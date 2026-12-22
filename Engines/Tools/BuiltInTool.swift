import Foundation

/// A tool that runs on the device. A write or external tool is asked about every time it runs (PLAN LA1).
protocol BuiltInTool: Sendable {
    /// The name the model calls it by. Letters, digits and `_`.
    var name: String { get }
    var title: String { get }
    var summary: String { get }
    var description: String { get }
    var schema: JSONSchema { get }
    /// The tool needs an internet connection, so it is left out while the device is offline.
    var needsNetwork: Bool { get }
    var sideEffect: ToolSideEffect { get }
    /// A write that runs without asking because the reply shows what it changed with Undo. It asks after all when
    /// `approvalNote` gives a reason.
    var undoesInsteadOfAsking: Bool { get }
    /// The source a reply shows for a call: this device, unless the tool sends its work to a service.
    var sourceID: String { get }
    /// What the approval card says for this write or external call, in place of the general line: the call's own payload.
    /// A call that cannot run throws its sentence here, so no card asks about it.
    func approvalNote(for arguments: JSONValue) async throws -> String?
    /// Device data the tool needs iOS to allow first. The host asks before the tool's deadline starts.
    var permission: DevicePermission? { get }
    func run(_ arguments: JSONValue) async throws -> String
    /// The answer with what it cost; most tools give only text.
    func runOutput(_ arguments: JSONValue) async throws -> BuiltInOutput
}

struct BuiltInOutput: Sendable {
    var text: String
    var costUSD: Decimal? = nil
}

extension BuiltInTool {
    var needsNetwork: Bool { false }
    var sideEffect: ToolSideEffect { .read }
    var undoesInsteadOfAsking: Bool { false }
    var sourceID: String { ToolSourceCatalog.device.id }
    func approvalNote(for arguments: JSONValue) async throws -> String? { nil }
    var permission: DevicePermission? { nil }

    func runOutput(_ arguments: JSONValue) async throws -> BuiltInOutput {
        BuiltInOutput(text: try await run(arguments))
    }

    var spec: ToolSpec {
        ToolSpec(name: name, title: title, description: description, schema: schema, sideEffect: sideEffect)
    }
}

/// A failure the model should read and may recover from ("division by zero"). It ends up in a `ToolResult` with `isError`.
struct BuiltInToolError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Cuts text to `limit` characters and says so, so one answer cannot fill a small context window.
func clippedText(_ text: String, limit: Int) -> String {
    guard text.count > limit else { return text }
    return String(text.prefix(limit)) + "\n[Cut at \(limit) characters.]"
}

struct DeadlineError: LocalizedError, Equatable {
    let seconds: Double
    var errorDescription: String? { "The tool took longer than \(String(format: "%g", seconds)) seconds and was stopped." }
}

/// Runs `operation` and gives up after `seconds`, cancelling it. The operation must honor cancellation.
func withDeadline<T: Sendable>(
    _ seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw DeadlineError(seconds: seconds)
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw CancellationError() }
        return first
    }
}

/// Runs a tool call under a deadline. The user hears "cancelled" for a cancellation and the error's own text for
/// anything else, including a timeout. `success` turns the operation's value into the result.
func toolResult<T: Sendable>(
    for call: ToolCall,
    deadline seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T,
    success: (T) -> ToolResult
) async -> ToolResult {
    do {
        return success(try await withDeadline(seconds, operation))
    } catch is CancellationError {
        return ToolResult(callID: call.id, name: call.name, text: "The tool call was cancelled.", isError: true)
    } catch {
        return ToolResult(callID: call.id, name: call.name, text: error.localizedDescription, isError: true)
    }
}

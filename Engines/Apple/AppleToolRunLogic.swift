import Foundation

/// Where the tools of a session send their calls: the turn that runs now. A kept session lives across turns, but each turn
/// has its own host, scope and stream, so a tool made on the first turn must not call the first turn's.
final class AppleToolRoute: @unchecked Sendable {
    private struct Turn {
        let host: any ToolHost
        let scope: ToolRunScope
        let emit: @Sendable (ModelPart) -> Void
    }

    private let lock = NSLock()
    private var turn: Turn?

    func bind(host: any ToolHost, scope: ToolRunScope, emit: @escaping @Sendable (ModelPart) -> Void) {
        lock.withLock { turn = Turn(host: host, scope: scope, emit: emit) }
    }

    func run(name: String, argumentsJSON: String) async -> String {
        guard let current = lock.withLock({ turn }) else { return "Error: this tool is not available." }
        return await current.scope.run(name: name, argumentsJSON: argumentsJSON, host: current.host, emit: current.emit)
    }
}

final class ToolRunScope: @unchecked Sendable {
    private let lock = NSLock()
    private var running: [String: Task<ToolResult, Never>] = [:]
    private var finished = 0
    private var cancelled = false

    var finishedCalls: Int { lock.withLock { finished } }

    func cancelAll() {
        let tasks = lock.withLock { () -> [Task<ToolResult, Never>] in
            cancelled = true
            return Array(running.values)
        }
        for task in tasks { task.cancel() }
    }

    func run(
        name: String,
        argumentsJSON: String,
        host: any ToolHost,
        emit: @Sendable (ModelPart) -> Void,
        makeID: @Sendable () -> String = { UUID().uuidString }
    ) async -> String {
        Self.modelText(for: await run(ToolCall(id: makeID(), name: name, argumentsJSON: argumentsJSON), host: host, emit: emit))
    }

    func run(_ call: ToolCall, host: any ToolHost, emit: @Sendable (ModelPart) -> Void) async -> ToolResult {
        emit(.toolCall(call))
        let result = await execute(call, on: host)
        emit(.toolResult(result))
        lock.withLock { finished += 1 }
        return result
    }

    private func execute(_ call: ToolCall, on host: any ToolHost) async -> ToolResult {
        // After cancelAll the host still runs, but it sees a cancelled task and answers with an error result. The task
        // checks for itself: it can start before the caller's cancel below reaches it.
        let task = Task {
            if lock.withLock({ cancelled }) { withUnsafeCurrentTask { $0?.cancel() } }
            return await host.execute(call)
        }
        let accepted = lock.withLock { () -> Bool in
            if cancelled { return false }
            running[call.id] = task
            return true
        }
        if !accepted { task.cancel() }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        lock.withLock { running[call.id] = nil }
        return result
    }

    /// The host has already cut the result to the model's `ToolProfile`; an error is marked as one.
    static func modelText(for result: ToolResult) -> String {
        result.isError ? "Error: " + result.text : result.text
    }
}

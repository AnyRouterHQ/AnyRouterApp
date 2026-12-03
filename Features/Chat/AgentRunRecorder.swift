import Foundation

struct RunRecordingApprover: ToolApproving {
    let base: any ToolApproving
    let decided: [String: ToolDecision]
    let asking: @MainActor @Sendable (ToolApprovalRequest) -> Void
    let answered: @MainActor @Sendable (ToolApprovalRequest, ToolDecision) -> Void

    func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
        if let decision = decided[request.call.id] { return decision }
        await asking(request)
        let decision = await base.decide(request)
        await answered(request, decision)
        return decision
    }
}

struct RunRecordingHost: ToolHost {
    let base: any ToolHost
    let order: [String]
    let round: @MainActor @Sendable (String, [ToolCall]) -> Void
    let recite: @MainActor @Sendable () -> String?
    let ended: @MainActor @Sendable ([AgentRound]) -> Void

    var specs: [ToolSpec] { ToolSnapshotLogic.ordered(base.specs, by: order) }

    func execute(_ call: ToolCall) async -> ToolResult { await base.execute(call) }

    func sourceID(forTool name: String) -> String? { base.sourceID(forTool: name) }

    func willRun(_ text: String, calls: [ToolCall]) async { await round(text, calls) }

    func recitation() async -> String? { await recite() }

    func runEnded(sending rounds: [AgentRound]) async { await ended(rounds) }
}

import Foundation

struct ToolChain: Equatable {
    struct Row: Equatable, Identifiable {
        let id: String
        let icon: ToolSource.Icon
        let name: String
        let summary: String?
        let resultHint: String?
        let title: String
        let status: TraceStatus
    }

    let rows: [Row]
    let isCollapsed: Bool
    let heading: String
    var foldedRows: [Row] { isCollapsed ? rows.filter { $0.status.staysVisible } : rows }

    init(steps: [ToolStep], answerStarted: Bool) {
        rows = steps.map { step in
            Row(id: step.id, icon: ToolRowLogic.icon(for: step.call.name, sourceID: step.sourceID),
                name: ToolRowLogic.displayName(for: step.call.name), summary: ToolRowLogic.summary(for: step.call),
                resultHint: ToolRowLogic.resultHint(for: step), title: ToolRowLogic.title(for: step), status: ToolRowLogic.status(of: step))
        }
        let running = rows.contains { $0.status == .running }
        isCollapsed = answerStarted && !running && !rows.isEmpty
        heading = ToolChain.heading(steps: steps, failed: rows.filter { $0.status == .failed }.count, running: running)
    }

    static func heading(steps: [ToolStep], failed: Int, running: Bool) -> String {
        if running { return steps.count == 1 ? String(localized: "Using 1 tool") : String(localized: "Using \(steps.count) tools") }
        let summary = ToolSummary.text(for: steps)
        return failed > 0 ? String(localized: "\(summary) (\(failed) failed)") : summary
    }
}

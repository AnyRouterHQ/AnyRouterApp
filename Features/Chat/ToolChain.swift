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
    /// The one line that stands for the calls until the reader opens it.
    let heading: String
    /// Nil once every call has ended: how each one ended is in the words and in the open list.
    let status: TraceStatus?
    /// The rows that stay under the folded line, because they wait for the person: a call that asks first, and one that
    /// points to a switch in Settings.
    let foldedRows: [Row]

    /// `asking` is the call whose approval card is open.
    init(steps: [ToolStep], asking: String? = nil) {
        let rows = steps.map { step in
            Row(id: step.id, icon: ToolRowLogic.icon(for: step.call.name, sourceID: step.sourceID),
                name: ToolRowLogic.displayName(for: step.call.name), summary: ToolRowLogic.summary(for: step.call),
                resultHint: ToolRowLogic.resultHint(for: step), title: ToolRowLogic.title(for: step), status: ToolRowLogic.status(of: step))
        }
        let waiting = Set(steps.filter { $0.id == asking || $0.result?.display == .openSettings }.map(\.id))
        self.rows = rows
        foldedRows = rows.filter { waiting.contains($0.id) }
        heading = ToolChain.heading(steps: steps, rows: rows)
        status = steps.contains { $0.id == asking } ? .awaitingApproval : rows.contains { $0.status == .running } ? .running : nil
    }

    private static func heading(steps: [ToolStep], rows: [Row]) -> String {
        let running = rows.filter { $0.status == .running }
        if running.count > 1 { return String(localized: "Using \(running.count) tools") }
        if let only = running.first { return only.title }
        let summary = ToolSummary.text(for: steps)
        let failed = rows.count(where: { $0.status == .failed })
        let denied = rows.count(where: { $0.status == .denied })
        switch (failed, denied) {
        case (0, 0): return summary
        case (_, 0): return String(localized: "\(summary) (\(failed) failed)")
        case (0, _): return String(localized: "\(summary) (\(denied) not allowed)")
        default: return String(localized: "\(summary) (\(failed) failed, \(denied) not allowed)")
        }
    }
}

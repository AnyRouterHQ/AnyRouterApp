import SwiftUI
import UIKit

/// One row for each call, in the order of `rows`.
struct ToolStepList: View {
    let rows: [ToolChain.Row]
    let steps: [ToolStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if let step = steps.first(where: { $0.id == row.id }) { ToolStepRow(row: row, step: step) }
            }
        }
    }
}

/// One call: its symbol, name, a short argument summary, a status and the same chevron as the rows above it.
/// Tap for the arguments and the result. A Button, not a DisclosureGroup, which would tint the chevron with the accent.
struct ToolStepRow: View {
    let row: ToolChain.Row
    let step: ToolStep
    @State private var isOpen = false
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL

    private var approval: ToolApprovalRequest? {
        guard let request = app.toolApprovals.pending?.request, request.call.id == step.call.id else { return nil }
        return request
    }

    private var status: TraceStatus { approval == nil ? row.status : .awaitingApproval }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isOpen.toggle() } label: { label }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityHint(isOpen ? "Hides the result and arguments" : "Shows the result and arguments")
                .accessibilityIdentifier("tool.row")
            if let approval {
                ToolApprovalCard(request: approval) { app.toolApprovals.resolveCurrent($0) }
                    .padding(.bottom, 8)
            }
            // Outside the details, so a refused call shows the way to its switch without a tap. `.photos` is not drawn yet.
            if step.result?.display == .openSettings {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("tool.open-settings")
                .padding(.bottom, 8)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    if let result = step.result {
                        ToolDetailText(title: "Result", text: ToolRowLogic.displayResult(result.text))
                    }
                    ToolDetailText(title: "Arguments", text: ToolRowLogic.prettyJSON(step.call.argumentsJSON))
                }
                .padding(.top, 4)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: isOpen)
    }

    private var label: some View {
        TraceRow(status: status, isExpanded: isOpen) {
            ToolSourceIcon(icon: row.icon)
        } title: {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.footnote.weight(.medium))
                if let summary = row.summary {
                    Text(summary).font(.caption).lineLimit(1).truncationMode(.middle)
                }
                if let hint = row.resultHint {
                    Text(hint).font(.caption).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        // One element that reads the full sentence, so VoiceOver and the UI tests get the same words as before.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.title)
        .accessibilityValue(row.resultHint.map { "\(status.accessibilityText). \($0)" } ?? status.accessibilityText)
    }
}

private struct ToolDetailText: View {
    let title: String
    let text: String
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(showsAll ? nil : 6)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if ToolRowLogic.exceedsPreview(text) {
                Button(showsAll ? "Show less" : "Show more") { showsAll.toggle() }
                    .font(.caption)
                    .frame(minHeight: 44)
            }
        }
    }
}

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

/// One call on one line: its symbol, what it did in plain words with the site, and a quiet mark of how it went. Tap for
/// its page with the result and the arguments, which are never in the chat itself. A call that asks first has its card
/// over the field (`PendingApprovalBar`).
struct ToolStepRow: View {
    let row: ToolChain.Row
    let step: ToolStep
    @State private var showsDetail = false
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    private var status: TraceStatus {
        app.toolApprovals.pending?.request.call.id == step.call.id ? .awaitingApproval : row.status
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { showsDetail = true } label: { label }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityHint("Shows the result and arguments")
                .accessibilityIdentifier("tool.row")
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
        }
        .sheet(isPresented: $showsDetail) { ToolStepDetail(row: row, step: step, status: status) }
    }

    private var label: some View {
        TraceRow(status: status, isExpanded: false) {
            ToolSourceIcon(icon: row.icon)
        } title: {
            Text(row.title)
                .lineLimit(typeSize > .large ? 3 : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
        }
        // One element that reads the full sentence, so VoiceOver and the UI tests get the same words as before.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.title)
        .accessibilityValue(row.resultHint.map { "\(status.accessibilityText). \($0)" } ?? status.accessibilityText)
    }
}

/// The page of one call: what it did, what came back and what it was asked with.
private struct ToolStepDetail: View {
    let row: ToolChain.Row
    let step: ToolStep
    let status: TraceStatus
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(row.title).textSelection(.enabled)
                    LabeledContent("Status", value: status.accessibilityText)
                    if let summary = row.summary { Text(summary).textSelection(.enabled) }
                    if let hint = row.resultHint { Text(hint).textSelection(.enabled) }
                }
                if let result = step.result {
                    Section("Result") { code(ToolRowLogic.displayResult(result.text)) }
                }
                Section("Arguments") { code(ToolRowLogic.prettyJSON(step.call.argumentsJSON)) }
            }
            .navigationTitle(row.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
            .accessibilityIdentifier("tool.detail")
        }
    }

    private func code(_ text: String) -> some View {
        Text(text)
            .font(.footnote.monospaced())
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

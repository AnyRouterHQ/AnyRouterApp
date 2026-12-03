import SwiftUI

struct ToolApprovalCard: View {
    let request: ToolApprovalRequest
    let answer: (ToolDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ToolApprovalPrompt.title(for: request)).font(.subheadline.weight(.semibold))
            Text(ToolApprovalPrompt.message(for: request))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            // Large controls keep the 44 pt hit area; they wrap to a column when one row does not fit (large text).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            .controlSize(.large)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tool-approval.inline")
    }

    @ViewBuilder private var buttons: some View {
        Button { answer(.allowOnce) } label: { Text("Allow once").prominentLabel() }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("tool-approval.inline.allow-once")
        // Same rule as the dialog: only the first-use note about a public web service is remembered.
        if request.canRemember {
            Button("Allow, don't show again") { answer(.alwaysAllow) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("tool-approval.inline.always-allow")
        }
        Button("Don't allow", role: .cancel) { answer(.deny) }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("tool-approval.inline.deny")
    }
}

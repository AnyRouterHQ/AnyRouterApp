import SwiftUI

struct ToolApprovalCard: View {
    let request: ToolApprovalRequest
    let answer: (ToolDecision) -> Void
    /// The message's own height, so a short one takes its room and a long one scrolls.
    @State private var messageHeight: CGFloat = 0

    /// Above the field with large buttons, a longer message would push the card off the screen.
    private static let messageLimit: CGFloat = 132

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The site first: it is what the user decides on.
            if let site = ToolApprovalPrompt.site(for: request) {
                Text(site).font(.headline).accessibilityAddTraits(.isHeader)
            }
            Text(ToolApprovalPrompt.title(for: request)).font(.subheadline.weight(.semibold))
            // Never cut short: an address is what the user allows.
            ScrollView {
                Text(ToolApprovalPrompt.message(for: request))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { messageHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(messageHeight, Self.messageLimit))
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

/// The card of the call that waits for the person in `reply`, over the field. In the list it sat below the end of the
/// view, under the field (TestFlight #113). A change to the app has a card of its own (`AppControlCards`).
struct PendingApprovalBar: View {
    let reply: MessageRecord?
    @Environment(AppState.self) private var app

    var body: some View {
        if let request = app.toolApprovals.pending?.request, request.change == nil,
           reply?.toolSteps.contains(where: { $0.call.id == request.call.id }) == true {
            ToolApprovalCard(request: request) { app.toolApprovals.resolveCurrent($0) }
                .readableWidth()
                .padding(.bottom, 8)
        }
    }
}

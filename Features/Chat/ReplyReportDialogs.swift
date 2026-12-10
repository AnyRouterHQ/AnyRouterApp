import SwiftUI

/// The state of one reply's report: the reason dialog, then a short confirmation or the failure.
@MainActor @Observable
final class ReplyReportPrompt {
    var asking = false
    var notice: String?
}

extension View {
    /// "Report Reply": a reason dialog (stock confirmation dialog), a send, and a short alert that says it went.
    func reportReplyDialogs(
        _ prompt: ReplyReportPrompt, modelID: String?, metadata: ResponseMetadata?,
        send: @escaping @Sendable (ReplyReport) async throws -> Void
    ) -> some View {
        modifier(ReplyReportDialogs(prompt: prompt, modelID: modelID, metadata: metadata, send: send))
    }
}

private struct ReplyReportDialogs: ViewModifier {
    @Bindable var prompt: ReplyReportPrompt
    let modelID: String?
    let metadata: ResponseMetadata?
    let send: @Sendable (ReplyReport) async throws -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Report this reply", isPresented: $prompt.asking, titleVisibility: .visible) {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.title) { submit(reason) }
                }
            } message: {
                Text("AnyRouter gets the model name and the reason, not your chat. We review reports within 24 hours.")
            }
            .alert(prompt.notice ?? "", isPresented: Binding(get: { prompt.notice != nil }, set: { if !$0 { prompt.notice = nil } })) {
                Button("OK", role: .cancel) {}
            }
    }

    private func submit(_ reason: ReportReason) {
        let report = ReplyReport.make(modelID: modelID, metadata: metadata, reason: reason)
        Task {
            do {
                try await send(report)
                prompt.notice = "Thanks. Your report was sent."
            } catch {
                prompt.notice = AccountClient.failureText(error, action: "send a report")
            }
        }
    }
}

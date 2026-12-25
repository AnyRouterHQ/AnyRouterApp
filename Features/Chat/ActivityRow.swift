import SwiftUI

/// Everything the reply did before its answer, as one line: what it thought and the tools it called. Open, the thought comes
/// first and then a row for each call. Folded, only the calls that wait for the person stay under the line.
struct ActivityRow: View {
    let activity: ReplyActivity
    @State private var isOpen = false
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chain = ToolChain(steps: activity.steps, asking: app.toolApprovals.pending?.request.call.id)
        VStack(alignment: .leading, spacing: 0) {
            Button { isOpen.toggle() } label: { label(chain) }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityHint(isOpen ? "Hides the steps" : "Shows the steps")
                .accessibilityIdentifier("reply.activity")
            if isOpen, let thought = activity.reasoning {
                Text(thought.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, TraceRowMetrics.contentInset)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                    .accessibilityIdentifier("reasoning.text")
            }
            ToolStepList(rows: isOpen ? chain.rows : chain.foldedRows, steps: activity.steps)
                .padding(.leading, TraceRowMetrics.contentInset)
        }
        .animation(reduceMotion ? nil : .snappy, value: isOpen)
    }

    private func label(_ chain: ToolChain) -> some View {
        TraceRow(symbol: activity.symbol, status: chain.status, isExpanded: isOpen) {
            VStack(alignment: .leading, spacing: 0) {
                Text(activity.heading(chain))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .shimmering(activity.isThinking && chain.status == nil)
                if !isOpen, let line = activity.liveThought(chain) {
                    Text(line).font(.caption).lineLimit(1)
                }
            }
        }
    }
}

/// A band of light that sweeps over the text while `active`. Still under Reduce Motion.
/// Driven by a timeline, not a repeating animation: the frames stop as soon as the reasoning ends or the row
/// leaves the screen, where a `repeatForever` animation can keep running on a state nothing shows.
private struct Shimmer: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if active && !reduceMotion {
            TimelineView(.animation) { timeline in
                let phase = -0.5 + 1.5 * timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                content
                    .overlay {
                        content
                            .foregroundStyle(.primary)
                            .mask {
                                GeometryReader { proxy in
                                    LinearGradient(colors: [.clear, .black, .clear], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: proxy.size.width * 0.6)
                                        .offset(x: proxy.size.width * phase)
                                }
                            }
                    }
            }
        } else {
            content
        }
    }
}

extension View {
    func shimmering(_ active: Bool) -> some View { modifier(Shimmer(active: active)) }
}

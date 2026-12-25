import SwiftUI

/// Everything the reply did before its answer, as one line: what happens now, or what was done and how long it took. Open,
/// the first lines of the thought come first and then a line for each call. Folded, only a call that points to Settings
/// stays under it.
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
                ThoughtText(text: thought.text)
                    .padding(.leading, TraceRowMetrics.contentInset)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
            ToolStepList(rows: isOpen ? chain.rows : chain.foldedRows, steps: activity.steps)
                .padding(.leading, TraceRowMetrics.contentInset)
        }
        .animation(reduceMotion ? nil : .snappy, value: isOpen)
    }

    private func label(_ chain: ToolChain) -> some View {
        TraceRow(symbol: activity.symbol, status: chain.status, isExpanded: isOpen) {
            Text(activity.heading(chain))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shimmering(activity.isGenerating && chain.status == nil)
        }
    }
}

/// What the model thought, its first lines only: a long thought is read on request.
private struct ThoughtText: View {
    let text: String
    @State private var showsAll = false

    var body: some View {
        // The limit goes with the button: a thought that is cut always has the way to the rest.
        let isLong = ToolRowLogic.exceedsPreview(text, characters: 200)
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(showsAll || !isLong ? nil : 6)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("reasoning.text")
            if isLong {
                Button(showsAll ? "Show less" : "Show more") { showsAll.toggle() }
                    .font(.footnote)
                    .frame(minHeight: 44)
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

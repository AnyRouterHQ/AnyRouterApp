import SwiftUI

extension AgentTaskState {
    /// Never the only sign: the ring has a symbol and the row has words.
    var color: Color {
        switch self {
        case .working: .accentColor
        case .needsApproval, .needsInput, .review, .appClosed: .orange
        case .done: .green
        case .failed: .red
        case .stopped: .secondary
        }
    }
}

/// Fills with the steps that are done, around a symbol for the state.
struct TaskRing: View {
    let state: AgentTaskState
    let steps: [AgentTaskStep]
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = AgentTaskLogic.fraction(state, steps: steps)
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 3)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(state.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: AgentTaskLogic.symbol(state)).font(.footnote.weight(.semibold)).foregroundStyle(state.color)
        }
        .padding(2)
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .default, value: fraction)
        .accessibilityHidden(true)
    }
}

/// A task in the list of Tasks and under the reply that started it.
struct TaskRow: View {
    let item: AgentTaskItem
    let now: Date
    /// Only where the tasks of more than one bot are listed.
    var showsBot = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let age = Text(AgentTaskLogic.age(item.date, now: now)).font(.subheadline).foregroundStyle(.secondary)
        HStack(alignment: .top, spacing: 12) {
            TaskRing(state: item.state, steps: item.steps)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Spacer(minLength: 8)
                    if !typeSize.isAccessibilitySize { age }
                }
                Text(AgentTaskLogic.line(item))
                    .font(.subheadline)
                    .foregroundStyle(item.group.needsAttention ? .primary : .secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                if showsBot, item.title != item.botName { Text(item.botName).font(.footnote).foregroundStyle(.secondary) }
                if typeSize.isAccessibilitySize { age }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(AgentTaskLogic.progress(item.steps) ?? "")
    }
}

/// The tasks that a reply of a bot started. A tap opens the task.
struct TaskMessageParts: ViewModifier {
    let message: MessageRecord
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell

    func body(content: Content) -> some View {
        if message.role == .assistant, message.toolSteps.contains(where: { $0.call.name == AgentTaskLogic.startName }) {
            let items = app.agents.agentTasks(startedBy: message.id).map { app.agents.item(of: $0) }
            VStack(alignment: .leading, spacing: 8) {
                content
                ForEach(items) { item in
                    Button { shell.openTask(item.id) } label: {
                        TimelineView(.everyMinute) { TaskRow(item: item, now: $0.date) }
                            .padding(12)
                            .cardSurface()
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the task")
                    .accessibilityIdentifier("chat.task.\(item.id)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

import Charts
import SwiftUI

/// What the model reads before its next answer, part by part, and the way to take something out or to compact (AC-21).
struct ContextSheet: View {
    @Bindable var chat: ChatViewModel
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var hasFailed = false

    var body: some View {
        NavigationStack {
            List {
                if let use = chat.contextUse {
                    Section { ContextBar(use: use, cost: ContextUseLogic.cost(use, pricing: chat.model?.cloud?.pricing)) }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    parts(use)
                }
                compactSection
            }
            .navigationTitle("Context")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
            .navigationDestination(for: ContextUse.Part.self) { part in
                switch part {
                case .tools: ContextToolsPage(chat: chat)
                case .memory: ContextMemoryPage(chat: chat)
                default: ContextFilesPage(chat: chat)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { chat.refreshContext() }
        .onChange(of: app.tools.menuGroups(for: chat.model?.source)) { chat.refreshContext() }
    }

    private func parts(_ use: ContextUse) -> some View {
        let sizes = ContextUseLogic.sizes(use)
        return Section {
            ForEach(use.shares) { share in
                let row = ContextPartRow(share: share, size: sizes[share.part])
                Group {
                    if [.files, .tools, .memory].contains(share.part) { NavigationLink(value: share.part) { row } } else { row }
                }
                .accessibilityIdentifier("context.part.\(share.part.rawValue)")
            }
        } footer: {
            Text("The sizes are estimates. The model reads all of this before each answer. Open a row to take something out.")
        }
    }

    @ViewBuilder private var compactSection: some View {
        if chat.canCompact || chat.isCompacting {
            Section {
                if chat.isCompacting {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(chat.statusNote ?? "")
                    }
                } else {
                    Button("Compact Now", systemImage: "rectangle.compress.vertical", action: compact)
                        .accessibilityIdentifier("context.compact")
                }
            } footer: {
                if hasFailed, let error = chat.errorMessage { Text(error).foregroundStyle(.red) }
            }
        }
    }

    /// The note it makes is in the chat, so the sheet goes away once it is there.
    private func compact() {
        let count = chat.compactions.count
        Task {
            await chat.compactConversation()?.value
            if chat.compactions.count > count { dismiss() } else { hasFailed = true }
        }
    }
}

/// How full the window is, with one length per part. The rows below say the same in words.
private struct ContextBar: View {
    let use: ContextUse
    let cost: String?
    @ScaledMetric(relativeTo: .headline) private var thickness: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    heading
                    Spacer()
                    price
                }
                VStack(alignment: .leading, spacing: 2) {
                    heading
                    price
                }
            }
            Chart(use.shares) { share in
                BarMark(x: .value("Tokens", share.tokens))
                    .foregroundStyle(share.part.color)
            }
            .chartXScale(domain: 0...max(use.window ?? 0, use.total, 1))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartPlotStyle { $0.background(Color(.tertiarySystemFill)) }
            .frame(height: thickness)
            .clipShape(.capsule)
            .accessibilityHidden(true)
        }
        .padding(.horizontal)
    }

    private var heading: some View {
        Text(ContextUseLogic.heading(use)).font(.title3.bold()).accessibilityIdentifier("context.heading")
    }

    @ViewBuilder private var price: some View {
        if let cost { Text(cost).font(.subheadline).foregroundStyle(.secondary) }
    }
}

private struct ContextPartRow: View {
    let share: ContextUse.Share
    let size: String?

    var body: some View {
        ListRow(ContextUseLogic.title(of: share.part), subtitle: ContextUseLogic.detail(of: share)) {
            Image(systemName: "circle.fill").font(.caption).foregroundStyle(share.part.color).accessibilityHidden(true)
        } accessory: {
            if let size { Text(size).foregroundStyle(.secondary).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The files and results the model reads again with each answer, and those that were taken out (AC-22).
private struct ContextFilesPage: View {
    let chat: ChatViewModel

    var body: some View {
        let items = chat.contextUse?.items ?? []
        List {
            Section {
                ForEach(items.filter { !$0.isLeftOut }) { item in
                    row(item, action: "Take out \(item.title)", symbol: "xmark") { chat.takeOut(item) }
                }
            } footer: {
                Text("Taking one out keeps it in the chat. The model does not read it any more.")
            }
            if items.contains(where: \.isLeftOut) {
                Section("Taken out") {
                    ForEach(items.filter(\.isLeftOut)) { item in
                        row(item, action: "Put back \(item.title)", symbol: "plus") { chat.putBack(item) }
                    }
                }
            }
        }
        .navigationTitle("Files and Pages")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: ContextItem, action: String, symbol: String, run: @escaping () -> Void) -> some View {
        ListRow(item.title, subtitle: ContextUseLogic.size(of: item, window: chat.contextUse?.window)) {
            Image(systemName: item.symbol).accessibilityHidden(true)
        } accessory: {
            Button(action: run) {
                Image(systemName: symbol).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(action)
            .accessibilityIdentifier(item.isLeftOut ? "context.put-back" : "context.take-out")
        }
    }
}

private struct ContextToolsPage: View {
    let chat: ChatViewModel

    var body: some View {
        Form {
            Section {
                Toggle("Use tools in this chat", isOn: Binding(get: { chat.toolsEnabled }, set: { chat.setToolsEnabled($0) }))
                    .formSwitches()
                    .accessibilityIdentifier("context.tools")
                if chat.toolsEnabled { ComposerToolsMenu(model: chat) }
            } footer: {
                Text("The model reads what each tool does before each answer. Without tools it answers in one reply.")
            }
        }
        .navigationTitle("Tools")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ContextMemoryPage: View {
    let chat: ChatViewModel

    var body: some View {
        Form {
            Section {
                Toggle("Don't use memory in this chat", isOn: Binding(get: { chat.memoryOff }, set: { chat.setMemoryOff($0) }))
                    .formSwitches()
                    .accessibilityIdentifier("context.memory-off")
            } footer: {
                Text("Your memories stay in Settings > Memory.")
            }
        }
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
    }
}

import SwiftUI

/// What an agent remembers: its own items, and those all of the user's agents share.
struct AgentMemoryScreen: View {
    private enum Editor {
        case add(AgentMemoryScope)
        case edit(AgentMemoryItem)

        var title: String {
            switch self {
            case .add(.agent): "Add for This Agent"
            case .add(.user): "Add for All Your Agents"
            case .edit: "Edit Memory"
            }
        }
    }

    let agentID: String
    @Environment(AppState.self) private var app
    @State private var editor: Editor?
    @State private var text = ""
    @State private var failure: String?

    var body: some View {
        let items = app.agents.memory(for: agentID)
        let tidied = app.agents.tidiedCount(for: agentID)
        List {
            if tidied > 0 { tidiedRow(tidied) }
            section(
                "This Agent", items.filter { $0.scope == .agent },
                note: "The agent also saves what it learns here. It tidies its own notes and never changes yours.",
                empty: "Nothing yet")
            section(
                "All Your Agents", items.filter { $0.scope == .user },
                note: "Every agent of yours can use these.", empty: "Nothing yet")
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("agent-memory")
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("For This Agent") { open(.add(.agent)) }.accessibilityIdentifier("agent-memory.add.agent")
                    Button("For All Your Agents") { open(.add(.user)) }.accessibilityIdentifier("agent-memory.add.user")
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .accessibilityIdentifier("agent-memory.add")
            }
        }
        .alert(
            editor?.title ?? "", isPresented: Binding(get: { editor != nil }, set: { if !$0 { editor = nil } }),
            presenting: editor
        ) { editor in
            TextField("Memory", text: $text)
                .textInputAutocapitalization(.sentences)
                .accessibilityIdentifier("agent-memory.field")
            Button("Save") { save(editor) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Keep it short. It goes to the model the agent runs on.")
        }
        .failureAlert($failure)
    }

    private func tidiedRow(_ count: Int) -> some View {
        LabeledContent(AgentFormLogic.tidiedText(count)) {
            Button("Undo") { attempt { try app.agents.undoTidy(for: agentID) } }
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("agent-memory.undo-tidy")
        }
    }

    private func section(_ title: String, _ items: [AgentMemoryItem], note: String, empty: String) -> some View {
        Section {
            if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
            ForEach(items) { row($0) }
        } header: {
            Text(title)
        } footer: {
            Text(note)
        }
    }

    private func row(_ item: AgentMemoryItem) -> some View {
        Button { open(.edit(item)) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.text)
                Text(AgentFormLogic.memorySource(item.source)).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.primary)
        .swipeActions {
            Button(role: .destructive) { attempt { try app.agents.deleteMemory(item) } } label: {
                Label("Delete", systemImage: "trash")
            }
            .destructiveSwipe()
        }
        .accessibilityIdentifier("agent-memory.row")
    }

    private func open(_ next: Editor) {
        if case .edit(let item) = next { text = item.text } else { text = "" }
        editor = next
    }

    private func save(_ editor: Editor) {
        do {
            switch editor {
            case .add(let scope): try app.agents.addMemory(text, scope: scope, for: agentID)
            case .edit(let item): try app.agents.editMemory(item, text: text)
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

import SwiftUI

/// What an agent remembers: its own items, and those all of the user's agents share.
struct AgentMemoryScreen: View {
    private enum Editor {
        case add(AgentMemoryScope)
        case edit(AgentMemoryItem)

        var title: String {
            switch self {
            case .add(.agent): "Add for This Bot"
            case .add(.user): "Add for All Your Bots"
            case .edit: "Edit Memory"
            }
        }
    }

    let agentID: String
    @Environment(AppState.self) private var app
    @State private var editor: Editor?
    @State private var text = ""
    @State private var deleting: AgentMemoryItem?
    @State private var failure: String?

    var body: some View {
        let items = app.agents.memory(for: agentID)
        let tidied = app.agents.tidiedCount(for: agentID)
        List {
            if tidied > 0 { tidiedRow(tidied) }
            section(
                "This Bot", items.filter { $0.scope == .agent },
                note: "The bot also saves what it learns here. It tidies its own notes and never changes yours.",
                empty: "Nothing yet")
            section(
                "All Your Bots", items.filter { $0.scope == .user },
                note: "Every bot of yours can use these.", empty: "Nothing yet")
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("agent-memory")
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("For This Bot") { open(.add(.agent)) }.accessibilityIdentifier("agent-memory.add.agent")
                    Button("For All Your Bots") { open(.add(.user)) }.accessibilityIdentifier("agent-memory.add.user")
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
            // Also here, so deleting is not only behind a long press.
            if case .edit(let item) = editor { Button("Delete", role: .destructive) { deleting = item } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Keep it short. It goes to the model the bot runs on.")
        }
        .confirmationDialog(
            "Delete this memory?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { item in
            Button("Delete Memory", role: .destructive) { attempt { try app.agents.deleteMemory(item) } }
                .accessibilityIdentifier("agent-memory.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.text)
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
        .contextMenu { actions(item) }
        .accessibilityActions { actions(item) }
        .accessibilityIdentifier("agent-memory.row")
    }

    @ViewBuilder private func actions(_ item: AgentMemoryItem) -> some View {
        Button("Edit", systemImage: "pencil") { open(.edit(item)) }
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = item.text }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = item }
        }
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

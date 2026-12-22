import SwiftData
import SwiftUI

struct MemoriesUsedSheet: View {
    let hits: [MemoryHit]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var forgotten: Set<UUID> = []
    /// What Undo puts back, by memory id.
    @State private var copies: [UUID: MemoryRecord] = [:]
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(hits, id: \.memoryID) { row($0) }
                } footer: {
                    Text(failure ?? "These were in front of your question for this reply. Forget one to keep it out of later replies.")
                }
            }
            .navigationTitle("Memories used")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ hit: MemoryHit) -> some View {
        let isForgotten = forgotten.contains(hit.memoryID)
        return HStack(spacing: 8) {
            Text(hit.text)
                .foregroundStyle(isForgotten ? .secondary : .primary)
                .strikethrough(isForgotten)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !isForgotten {
                Button(role: .destructive) { forget(hit) } label: { buttonLabel("Forget") }
                    .accessibilityIdentifier("memory.forget")
            } else if let copy = copies[hit.memoryID] {
                Button { restore(copy) } label: { buttonLabel("Undo") }
                    .accessibilityIdentifier("memory.forget.undo")
            }
        }
        .buttonStyle(.borderless)
        .rowActions {
            if !isForgotten {
                Button("Forget", systemImage: "trash", role: .destructive) { forget(hit) }
            }
        }
    }

    private func buttonLabel(_ title: String) -> some View {
        Text(title).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }

    private func forget(_ hit: MemoryHit) {
        perform {
            let store = MemoryStore(context: context)
            if let record = try store.record(hit.memoryID) { copies[hit.memoryID] = MemoryStore.copy(record) }
            try store.forget(hit.memoryID)
            forgotten.insert(hit.memoryID)
        }
    }

    private func restore(_ copy: MemoryRecord) {
        let id = copy.id
        perform {
            try MemoryStore(context: context).restore(copy)
            forgotten.remove(id)
            copies[id] = nil
        }
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

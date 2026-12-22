import SwiftUI

struct PresetSheet: View {
    let store: PresetStore
    var onPick: (PromptPreset) -> Void
    var onSend: (PromptPreset) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var category: PromptPreset.Category?

    private var results: [PromptPreset] { PresetLogic.filter(store.all, category: category, query: query) }

    var body: some View {
        NavigationStack {
            List(results) { preset in
                Button { onPick(preset); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(preset.title, systemImage: preset.symbol).font(.headline)
                        Text(PresetOptionsLogic.summary(preset)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .foregroundStyle(.primary)
                .rowActions {
                    Button("Use", systemImage: "square.and.pencil") { onPick(preset); dismiss() }
                    if preset.action == nil {
                        Button("Send now", systemImage: "arrow.up.circle") { onSend(preset); dismiss() }
                    }
                }
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView("No presets match", systemImage: "magnifyingglass") }
            }
            .navigationTitle("Presets")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search presets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Category", selection: $category) {
                            Text("All").tag(PromptPreset.Category?.none)
                            ForEach(PromptPreset.Category.allCases) { value in
                                Text(value.title).tag(PromptPreset.Category?.some(value))
                            }
                        }
                    } label: {
                        Label("Category", systemImage: "line.3.horizontal.decrease")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationSizing(.form)
    }
}

struct PresetsSettingsSheet: View {
    let store: PresetStore
    @State private var editing: PromptPreset?
    @State private var creating = false
    @State private var undo: UndoNotice?

    var body: some View {
        Form {
            if let error = store.saveError {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }
            Section {
                ForEach(store.custom) { preset in
                    Button { editing = preset } label: { Label(preset.title, systemImage: preset.symbol) }
                        .foregroundStyle(.primary)
                        .rowActions {
                            Button("Edit", systemImage: "pencil") { editing = preset }
                        } delete: {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(preset) }
                        }
                }
                Button("Add preset", systemImage: "plus") { creating = true }
            } header: {
                Text("Your presets")
            } footer: {
                if store.custom.isEmpty { Text("Presets you add appear first in the chat.") }
            }
            Section {
                ForEach(store.all.filter { PasteOfferLogic.takesText($0) || store.offersOnPaste($0) }) { preset in
                    Toggle(isOn: Binding(
                        get: { store.offersOnPaste(preset) },
                        set: { store.setOffersOnPaste(preset.id, $0) }
                    )) {
                        Label(preset.title, systemImage: preset.symbol)
                    }
                }
            } header: {
                Text("Offer when pasting")
            } footer: {
                Text("When you paste text into a message, these presets appear above the keyboard. Tap one to apply it to the text.")
            }
            Section("Built-in presets") {
                ForEach(store.builtIns) { preset in
                    Toggle(isOn: Binding(
                        get: { !store.hiddenBuiltIns.contains(preset.id) },
                        set: { store.setBuiltInHidden(preset.id, hidden: !$0) }
                    )) {
                        Label(preset.title, systemImage: preset.symbol)
                    }
                }
                if store.hasHiddenBuiltIns {
                    Button("Show all built-ins") { store.resetBuiltIns() }
                }
            }
        }
        .formSwitches()
        .undoBar($undo)
        .navigationTitle("Presets")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $creating) { PresetEditor(store: store, preset: nil).presentationSizing(.form).formSwitches() }
        .sheet(item: $editing) { preset in
            PresetEditor(store: store, preset: preset, onDelete: { delete(preset) }).presentationSizing(.form).formSwitches()
        }
    }

    private func delete(_ preset: PromptPreset) {
        guard let index = store.custom.firstIndex(where: { $0.id == preset.id }) else { return }
        let deleted = store.custom[index]
        store.delete(id: deleted.id)
        undo = UndoNotice(text: "\(deleted.title) deleted") { store.restore(deleted, at: index) }
    }
}

private struct PresetEditor: View {
    let store: PresetStore
    let preset: PromptPreset?
    var onDelete: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var prompt = ""
    @State private var category: PromptPreset.Category = .explore
    @State private var offersOnPaste = false
    @State private var asksToDiscard = false

    private var hasChanges: Bool {
        guard let preset else { return !title.isEmpty || !prompt.isEmpty }
        return title != preset.title || prompt != preset.prompt || category != preset.category || offersOnPaste != preset.offerOnPaste
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                        .accessibilityIdentifier("preset-editor.title")
                    Picker("Category", selection: $category) {
                        ForEach(PromptPreset.Category.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Prompt") {
                    TextField("Prompt", text: $prompt, axis: .vertical).lineLimit(4...12)
                        .accessibilityIdentifier("preset-editor.prompt")
                }
                Section {
                    Toggle("Offer when pasting", isOn: $offersOnPaste)
                } footer: {
                    Text("Shown above the keyboard when you paste text into a message. The pasted text goes after the prompt.")
                }
                if preset != nil {
                    Section {
                        Button("Delete Preset", role: .destructive) {
                            dismiss()
                            onDelete()
                        }
                        .accessibilityIdentifier("preset-editor.delete")
                    }
                }
            }
            .formSwitches()
            .navigationTitle(preset == nil ? "New preset" : "Edit preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { if hasChanges { asksToDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save", role: .confirm) { save() }.disabled(!canSave) }
            }
        }
        .asksToDiscard(hasChanges, isAsking: $asksToDiscard)
        .onAppear {
            guard let preset else { return }
            title = preset.title
            prompt = preset.prompt
            category = preset.category
            offersOnPaste = preset.offerOnPaste
        }
    }

    private func save() {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if var preset {
            preset.title = title
            preset.prompt = prompt
            preset.category = category
            preset.offerOnPaste = offersOnPaste
            store.update(preset)
        } else {
            let added = store.add(title: title, prompt: prompt, category: category)
            if offersOnPaste { store.setOffersOnPaste(added.id, true) }
        }
        dismiss()
    }
}

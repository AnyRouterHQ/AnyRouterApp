import SwiftData
import SwiftUI

struct SkillsSettings: View {
    /// A skill's page shows a copy of the text, so deleting the record behind it cannot empty the page as it closes.
    private struct Opened: Hashable {
        let id: UUID
        let skill: Skill
        let isOn: Bool
    }

    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \SkillRecord.name) private var records: [SkillRecord]

    @State private var model = SkillsModel()
    @State private var asksForLink = false
    @State private var link = ""
    @State private var opened: Opened?
    @State private var undo: UndoNotice?

    private var store: SkillStore { SkillStore(context: context) }
    private var signedIn: Bool { app.account.state.isSignedIn }

    var body: some View {
        Form {
            if let failure = model.failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("settings.skills.error")
                }
            }
            Section {
                Text("A skill is a set of steps a cloud model reads when your request matches it. A skill never turns on a tool and never changes what you approve.")
                    .foregroundStyle(.secondary)
            }
            Section("Built in") {
                ForEach(SkillLogic.bundled) { skill in
                    label(name: skill.name, summary: skill.description, source: skill.source)
                        .accessibilityIdentifier("settings.skills.bundled")
                }
            }
            Section {
                if records.isEmpty {
                    ContentUnavailableView(
                        "No skills of your own",
                        systemImage: "list.bullet.clipboard",
                        description: Text("Import a SKILL.md from a link, or sync the skills in your AnyRouter hubs."))
                        .accessibilityIdentifier("settings.skills.empty")
                }
                ForEach(records) { row($0) }
            } header: {
                Text("Yours")
            }
            Section {
                Button { asksForLink = true } label: { Label("Import from URL", systemImage: "link") }
                    .disabled(model.isWorking)
                    .accessibilityIdentifier("settings.skills.import")
                Button {
                    if let tokens = app.tokens { Task { await model.sync(tokens: tokens, into: store) } }
                } label: {
                    HStack {
                        Label("Sync from AnyRouter", systemImage: "arrow.triangle.2.circlepath")
                        if model.isWorking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!signedIn || app.tokens == nil || model.isWorking)
                .accessibilityIdentifier("settings.skills.sync")
            } footer: {
                Text(model.syncNote ?? (signedIn ? "Syncing adds the skills in your AnyRouter hubs and removes the ones you took out." : "Sign in with AnyRouter to sync the skills in your hubs."))
            }
        }
        .formSwitches()
        .undoBar($undo)
        .navigationDestination(item: $opened) { opened in
            SkillPage(skill: opened.skill, isOn: opened.isOn) { on in
                if let record = record(opened.id) { setEnabled(record, on) }
            } onDelete: {
                self.opened = nil
                if let record = record(opened.id) { delete(record) }
            }
        }
        .alert("Import from URL", isPresented: $asksForLink) {
            TextField("https://example.com/SKILL.md", text: $link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("settings.skills.link")
            Button("Import") {
                let text = link
                link = ""
                Task { await model.importFromURL(text) }
            }
            Button("Cancel", role: .cancel) { link = "" }
        } message: {
            Text("A link to a SKILL.md file, https only, up to 64 KB.")
        }
        .alert(
            "Save this skill?",
            isPresented: Binding(get: { model.pending != nil }, set: { if !$0 { model.discardImport() } }),
            presenting: model.pending
        ) { _ in
            Button("Save") { model.confirmImport(into: store) }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(SkillImportLogic.preview(pending.draft))
        }
    }

    private func row(_ record: SkillRecord) -> some View {
        HStack(spacing: 0) {
            Toggle(isOn: Binding(get: { record.enabled }, set: { setEnabled(record, $0) })) {
                label(name: record.name, summary: record.summary, source: record.source.skillSource)
            }
            .accessibilityIdentifier("settings.skills.row")
            Button { opened = Opened(id: record.id, skill: record.skill, isOn: record.enabled) } label: {
                Label("Details of \(record.name)", systemImage: "chevron.right").labelStyle(.iconOnly)
                    // The HIG minimum hit area, inside the label so the button itself is 44 pt.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("settings.skills.open")
        }
        .rowActions {
            Button(record.enabled ? "Turn Off" : "Turn On", systemImage: record.enabled ? "pause.circle" : "play.circle") {
                setEnabled(record, !record.enabled)
            }
        } delete: {
            Button("Delete", systemImage: "trash", role: .destructive) { delete(record) }
        }
    }

    private func record(_ id: UUID) -> SkillRecord? { records.first { $0.id == id } }

    private func setEnabled(_ record: SkillRecord, _ on: Bool) {
        model.perform { try store.setEnabled(record, on) }
    }

    private func delete(_ record: SkillRecord) {
        let copy = SkillStore.copy(record)
        let name = record.name
        model.perform {
            try store.delete(record)
            undo = UndoNotice(text: "\(name) deleted") { model.perform { try store.restore(copy) } }
        }
    }

    private func label(name: String, summary: String, source: Skill.Source) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(source.label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// One skill of the user's own: its steps, its switch and Delete.
private struct SkillPage: View {
    let skill: Skill
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void
    @State private var isOn: Bool

    init(skill: Skill, isOn: Bool, onToggle: @escaping (Bool) -> Void, onDelete: @escaping () -> Void) {
        self.skill = skill
        self.onToggle = onToggle
        self.onDelete = onDelete
        _isOn = State(initialValue: isOn)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Use This Skill", isOn: $isOn)
                LabeledContent("Source", value: skill.source.label)
            } footer: {
                Text(skill.description)
            }
            Section("Steps") { Text(skill.body).textSelection(.enabled) }
            Section {
                Button("Delete Skill", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("settings.skills.delete")
            }
        }
        .formSwitches()
        .navigationTitle(skill.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: isOn) { onToggle(isOn) }
    }
}

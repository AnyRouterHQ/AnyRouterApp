import SwiftUI

/// Changes a bot. Nothing is stored before Save.
struct AgentFormSheet: View {
    private let agentID: String
    private let original: AgentDraft

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AgentDraft
    @State private var asksToDiscard = false
    @State private var failure: String?

    init(agent: AgentInstanceRecord) {
        agentID = agent.id
        original = AgentDraft(agent)
        _draft = State(initialValue: original)
    }

    private var hasChanges: Bool { draft != original }

    var body: some View {
        NavigationStack {
            Form {
                AgentIdentitySections(draft: $draft, agentID: agentID)
                AgentOptionsRow(draft: $draft, isNew: false)
            }
            .accessibilityIdentifier("agent-form")
            .navigationTitle("Edit Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if hasChanges { asksToDiscard = true } else { dismiss() } }
                        .accessibilityIdentifier("agent-form.cancel")
                        .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard Changes", role: .destructive) { dismiss() }
                                .accessibilityIdentifier("agent-form.discard")
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled(!AgentFormLogic.canSave(draft))
                        .accessibilityIdentifier("agent-form.save")
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .failureAlert($failure)
    }

    private func save() {
        do {
            try app.agents.update(agentID, with: draft)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Who a bot is and what it does: all that a bot needs from its user.
struct AgentIdentitySections: View {
    @Binding var draft: AgentDraft
    /// Nil for a bot that is not made yet.
    let agentID: String?
    @Environment(AppState.self) private var app

    var body: some View {
        Section {
            NavigationLink {
                BotFacePicker(avatar: avatar, others: app.agents.faces(besides: agentID))
            } label: {
                LabeledContent("Face") { AgentIcon(draft.icon, id: agentID ?? "", size: 52) }
            }
            .accessibilityIdentifier("agent-form.icon")
            TextField("Name", text: $draft.name)
                .accessibilityIdentifier("agent-form.name")
        }
        Section("What should it do?") {
            TextField("Its goal", text: $draft.setup.goal, axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("agent-form.goal")
        }
    }

    /// The stored text changes only when a part is chosen, so parts of a newer version stay as they are until then.
    private var avatar: Binding<BotAvatar> {
        Binding(get: { BotAvatar(icon: draft.icon, id: agentID ?? "") }, set: { draft.icon = $0.code })
    }
}

struct AgentOptionsRow: View {
    @Binding var draft: AgentDraft
    let isNew: Bool
    @Environment(ModelStore.self) private var models

    var body: some View {
        Section {
            NavigationLink {
                AgentOptionsScreen(draft: $draft, isNew: isNew)
            } label: {
                LabeledContent("More Options", value: AgentFormLogic.modelName(draft.modelRef, in: models.models))
            }
            .accessibilityIdentifier("agent-form.more")
        } footer: {
            if isNew { Text(AgentFormLogic.whereSaved(draft.setup.sync)) }
        }
    }
}

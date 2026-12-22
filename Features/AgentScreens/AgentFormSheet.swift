import SwiftUI

/// Makes an agent, or changes one. Nothing is stored before Save.
struct AgentFormSheet: View {
    private enum ModelChoice: Identifiable {
        case agent, background
        var id: Self { self }
    }

    private let agentID: String?
    private let original: AgentDraft
    private let onSave: (String) -> Void

    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AgentDraft
    @State private var choosingModel: ModelChoice?
    @State private var browsesModels = false
    @State private var asksToDiscard = false
    /// The model that was picked for scheduled runs and cannot do them.
    @State private var refusedModel: String?
    @State private var failure: String?

    init(new draft: AgentDraft, onSave: @escaping (String) -> Void) {
        self.init(agentID: nil, draft: draft, onSave: onSave)
    }

    init(agent: AgentInstanceRecord) {
        self.init(agentID: agent.id, draft: AgentDraft(agent), onSave: { _ in })
    }

    private init(agentID: String?, draft: AgentDraft, onSave: @escaping (String) -> Void) {
        self.agentID = agentID
        self.onSave = onSave
        original = draft
        _draft = State(initialValue: draft)
    }

    private var hasChanges: Bool { draft != original }

    var body: some View {
        NavigationStack {
            Form {
                nameSection
                goalSections
                modelSection
                toolsSection
                limitsSection
                // The store moves this switch for an agent that exists: its page asks what happens to the copy.
                if agentID == nil { savingSection }
            }
            .formSwitches()
            .accessibilityIdentifier("agent-form")
            .navigationTitle(agentID == nil ? "New Agent" : "Edit Agent")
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
        .sheet(item: $choosingModel, onDismiss: browseModelsIfAsked) { choice in
            ModelPickerSheet(currentID: choice == .agent ? draft.modelRef : draft.setup.fallbackModelRef) { model in
                switch choice {
                case .agent: draft.modelRef = model.id
                case .background: chooseBackground(model)
                }
            }
        }
        .sheet(isPresented: $browsesModels) { HubSheet().presentationSizing(.page) }
        .failureAlert($failure)
    }

    // MARK: - Sections

    private var nameSection: some View {
        Section {
            TextField("Name", text: $draft.name)
                .accessibilityIdentifier("agent-form.name")
            NavigationLink {
                AgentIconPicker(symbol: $draft.icon)
            } label: {
                LabeledContent("Icon") { AgentIcon(draft.icon) }
            }
            .accessibilityIdentifier("agent-form.icon")
        }
    }

    @ViewBuilder private var goalSections: some View {
        Section {
            TextField("Goal", text: $draft.setup.goal, axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("agent-form.goal")
        } header: {
            Text("Goal")
        } footer: {
            Text("What should this agent get done?")
        }
        Section {
            TextField("Optional", text: $draft.setup.instructions, axis: .vertical)
                .lineLimit(2...12)
                .accessibilityLabel("Instructions")
                .accessibilityIdentifier("agent-form.instructions")
        } header: {
            Text("Instructions")
        } footer: {
            Text("How it should work, such as the sources to use or the tone of its replies.")
        }
    }

    private var modelSection: some View {
        Section {
            modelRow("Model", id: "agent-form.model", ref: draft.modelRef) { choosingModel = .agent }
            if !AgentFormLogic.runsInBackground(draft.modelRef) {
                Text(AgentFormLogic.localModelNote)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let refusedModel {
                    ErrorLabel("\(refusedModel) can't run in the background either. Choose Apple Intelligence or an AnyRouter model.")
                }
                if let fallback = draft.setup.fallbackModelRef {
                    modelRow("Model for scheduled runs", id: "agent-form.background-model", ref: fallback) {
                        choosingModel = .background
                    }
                    Button("Wait Until I Open the App") { draft.setup.fallbackModelRef = nil }
                } else {
                    Button("Choose a Model for Scheduled Runs") { choosingModel = .background }
                        .accessibilityIdentifier("agent-form.background-model")
                }
            }
        } footer: {
            Text(AgentFormLogic.modelNote).accessibilityIdentifier("agent-form.model-note")
        }
    }

    private func modelRow(_ title: String, id: String, ref: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LabeledContent(title) {
                ModelLabel(
                    name: AgentFormLogic.modelName(ref, in: models.models),
                    brand: ModelBrand.resolve(id: ref ?? AppleFoundationEngine.modelID), style: .inline)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier(id)
    }

    private var toolsSection: some View {
        Section {
            NavigationLink {
                AgentToolsScreen(names: $draft.setup.toolNames)
            } label: {
                LabeledContent("Tools", value: AgentFormLogic.toolsText(draft.setup.toolNames))
            }
            .accessibilityIdentifier("agent-form.tools")
        }
    }

    private var limitsSection: some View {
        Section {
            Stepper(value: $draft.setup.maxRunsPerDay, in: AgentFormLogic.runsPerDay) {
                LabeledContent("Runs a day", value: draft.setup.maxRunsPerDay, format: .number)
            }
            .accessibilityIdentifier("agent-form.runs-per-day")
            Stepper(value: $draft.setup.maxToolRounds, in: AgentFormLogic.toolRounds) {
                LabeledContent("Tool rounds in a run", value: draft.setup.maxToolRounds, format: .number)
            }
            .accessibilityIdentifier("agent-form.tool-rounds")
        } header: {
            Text("Limits")
        } footer: {
            Text("A run that reaches a limit stops, and its page says why.")
        }
    }

    private var savingSection: some View {
        Section {
            if app.account.state.isSignedIn {
                Toggle("Save to AnyRouter", isOn: $draft.setup.sync)
                    .accessibilityIdentifier("agent-form.saving")
            } else {
                AgentSignInButton(failure: $failure) { draft.setup.sync = true }
            }
        } footer: {
            Text(AgentFormLogic.savingNote(isOn: draft.setup.sync))
        }
    }

    // MARK: - Actions

    private func chooseBackground(_ model: ModelDescriptor) {
        let isAble = AgentFormLogic.runsInBackground(model.id)
        refusedModel = isAble ? nil : model.shortName
        if isAble { draft.setup.fallbackModelRef = model.id }
    }

    /// Browse models opens over the form. The shell's own way would close the form and lose what was typed.
    private func browseModelsIfAsked() {
        guard shell.openHubAfterPicker else { return }
        shell.openHubAfterPicker = false
        browsesModels = true
    }

    private func save() {
        do {
            if let agentID {
                try app.agents.update(agentID, with: draft)
                dismiss()
            } else {
                let agent = try app.agents.create(draft)
                dismiss()
                onSave(agent.id)
            }
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct AgentIconPicker: View {
    @Binding var symbol: String?
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 56

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 12)], spacing: 12) {
                ForEach(AgentFormLogic.symbols, id: \.self) { name in
                    let isChosen = name == (symbol ?? AgentFormLogic.defaultSymbol)
                    Button {
                        symbol = name == AgentFormLogic.defaultSymbol ? nil : name
                        dismiss()
                    } label: {
                        AgentIcon(name).frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .overlay(alignment: .topTrailing) {
                        if isChosen { Image(systemName: "checkmark.circle.fill").imageScale(.small).accessibilityHidden(true) }
                    }
                    .accessibilityLabel(name.replacingOccurrences(of: ".", with: " "))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .accessibilityIdentifier("agent-icon.\(name)")
                }
            }
            .padding()
        }
        .navigationTitle("Icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AgentToolsScreen: View {
    /// Nil is the app's default tools.
    @Binding var names: [String]?
    @Environment(AppState.self) private var app

    var body: some View {
        let tools = AgentFormLogic.listed(app.tools.tools)
        Form {
            Section {
                Toggle("Default tools", isOn: Binding(
                    get: { names == nil }, set: { names = $0 ? nil : AgentFormLogic.ownTools(from: tools) }))
                    .accessibilityIdentifier("agent-tools.default")
            } footer: {
                Text("The tools that are on in Settings. Turn this off to choose them for this agent.")
            }
            if let names {
                Section("Tools") {
                    ForEach(tools) { tool in
                        Toggle(isOn: binding(tool.name, in: names)) {
                            ListRow(tool.title, subtitle: tool.description) {
                                ToolSourceIcon(icon: .symbol(ToolSourceCatalog.symbol(forTool: tool.name)))
                            }
                        }
                        .accessibilityIdentifier("agent-tools.\(tool.name)")
                    }
                }
                let missing = AgentFormLogic.missing(names, from: tools)
                if !missing.isEmpty {
                    Section {
                        ForEach(missing, id: \.self) { name in Toggle(name, isOn: binding(name, in: names)) }
                    } header: {
                        Text("Not Available Now")
                    } footer: {
                        Text("Chosen on another device, or from a server that is not connected.")
                    }
                }
            }
        }
        .formSwitches()
        .navigationTitle("Tools")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(_ name: String, in chosen: [String]) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(name) },
            set: { names = AgentFormLogic.setting(name, on: $0, in: chosen) })
    }
}

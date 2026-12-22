import SwiftUI

/// What a bot can do without: every part of its setup that starts with a good value. It changes the draft of the form
/// that opened it, so nothing is stored here.
struct AgentOptionsScreen: View {
    private enum ModelChoice: Identifiable {
        case agent, background
        var id: Self { self }
    }

    @Binding var draft: AgentDraft
    /// The store moves the saving switch for a bot that exists: its page asks what happens to the copy.
    let isNew: Bool

    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @State private var choosingModel: ModelChoice?
    @State private var browsesModels = false
    /// The model that was picked for scheduled runs and cannot do them.
    @State private var refusedModel: String?
    @State private var failure: String?

    var body: some View {
        Form {
            instructionsSection
            modelSection
            toolsSection
            limitsSection
            if isNew { savingSection }
        }
        .formSwitches()
        .accessibilityIdentifier("agent-options")
        .navigationTitle("More Options")
        .navigationBarTitleDisplayMode(.inline)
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

    private var instructionsSection: some View {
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
                Text("The tools that are on in Settings. Turn this off to choose them for this bot.")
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

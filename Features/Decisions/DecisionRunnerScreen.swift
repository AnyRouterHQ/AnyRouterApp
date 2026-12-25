import SwiftUI

struct DecisionRunnerScreen: View {
    @Environment(AppState.self) private var app
    @Binding var showsRecent: Bool
    @FocusState private var focus: DecisionField?
    @State private var showsQuestions = false
    @Environment(ShellModel.self) private var shell
    @Environment(AppSettings.self) private var settings
    @State private var showsModelPicker = false
    @State private var showsSaveApp = false
    @State private var appName = ""
    @State private var saveError: String?
    @State private var undo: UndoNotice?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = app.decisions
        Form {
            samplesRow(store)
            if store.app?.photoFirst == true { photoSection(store) }
            Section {
                TextField(
                    store.app?.inputHint ?? "Paste an email, a policy, an incident…", text: $store.state, axis: .vertical)
                    .lineLimit(6...14)
                    .focused($focus, equals: .state)
                    .disabled(store.phase == .running)
                    .accessibilityIdentifier("decisions-state")
            } footer: {
                if !store.state.isEmpty {
                    Text("\(store.state.count) of \(DecisionsLogic.maxStateCharacters) characters")
                }
            }
            if store.app?.photoFirst != true { photoSection(store) }
            Section {
                DisclosureGroup("Questions", isExpanded: $showsQuestions) { questionRows($store) }
            }
            if let saveError { Section { ErrorLabel(saveError) } }
            resultSections(store)
            if let current = store.app, store.savedApps.contains(where: { $0.id == current.id }) {
                Section {
                    Button("Delete App", role: .destructive) {
                        dismiss()
                        store.deleteApp(current.id)
                    }
                    .accessibilityIdentifier("decisions-delete-app")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(store.app?.title ?? "Custom decision")
        // Large: inline, the title, the model pill and Recent shared one bar and the pill read "Gemi…cision 1" on iPhone.
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if store.isSignedIn {
                ToolbarItem(placement: .topBarTrailing) { modelPill(store) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsRecent = true } label: { Label("Recent", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("decisions-recent")
            }
        }
        .undoBar($undo)
        .bottomActionBar(id: "decisions-run", isEnabled: store.canRun) {
            focus = nil
            Task { await store.run() }
        } label: {
            Text(store.phase == .running ? "Running" : "Run")
        } accessory: {
            if let reason = store.blocker, store.phase != .running {
                Text(reason).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showsModelPicker, onDismiss: { shell.openHubAfterPickerDismissed() }) {
            ModelPickerSheet(currentID: store.selectedModel?.id, requirement: store.requirement) { store.choose($0) }
        }
        .alert(CloudConsentLogic.title, isPresented: $store.asksForCloud) {
            Button(CloudConsentLogic.allowTitle) {
                settings.allow(.anyRouter)
                Task { await store.run() }
            }
            .accessibilityIdentifier("decisions.consent.allow")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(CloudConsentLogic.decisionMessage)
        }
        .alert("Save as app", isPresented: $showsSaveApp) {
            TextField("Name", text: $appName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                saveError = store.saveApp(named: appName)
                if saveError == nil { appName = "" }
            }
        } message: {
            Text("It joins the Apps list with these questions.")
        }
        .onAppear { showsQuestions = store.app == nil }
        .task {
            if DemoData.addsDecisionPhoto, store.images.isEmpty, store.showsImageInput { await store.addImages([DemoData.decisionPhoto(for: store.app?.id)]) }
        }
    }

    @ViewBuilder
    private func photoSection(_ store: DecisionsStore) -> some View {
        if store.showsImageInput || !store.images.isEmpty {
            DecisionPhotoSection(store: store)
        } else if store.app?.acceptsImages ?? true {
            Section {
                Button { showsModelPicker = true } label: {
                    Label("This model can't read photos. Choose another model.", systemImage: "photo.badge.exclamationmark")
                }
            }
        }
    }

    private func samplesRow(_ store: DecisionsStore) -> some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    if let current = store.app {
                        ForEach(current.samples, id: \.title) { sample in
                            Button(sample.title) { store.fill(with: sample) }
                                .accessibilityIdentifier("decisions-sample-\(sample.title)")
                        }
                    } else {
                        ForEach(DecisionsLogic.samples) { sample in
                            Button(sample.title) { store.fill(with: sample) }
                                .accessibilityIdentifier("decisions-sample-\(sample.title)")
                        }
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .padding(.horizontal)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func questionRows(_ store: Bindable<DecisionsStore>) -> some View {
        if let current = store.wrappedValue.app {
            ForEach(current.questions, id: \.id) { question in
                VStack(alignment: .leading) {
                    Text(question.prompt)
                    if !question.list.isEmpty {
                        Text(question.list.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        } else {
            ForEach(store.questions) { $question in
                QuestionRow(question: $question, focus: $focus) {
                    focus = nil
                    undo = store.wrappedValue.removeQuestion(question.id).map { UndoNotice(text: "Question removed", undo: $0) }
                }
            }
            Menu {
                Button("Yes/No", systemImage: "checkmark.circle") { store.wrappedValue.addQuestion(.yesNo) }
                Button("Choice", systemImage: "list.bullet") { store.wrappedValue.addQuestion(.choice) }
                Button("Score", systemImage: "gauge.medium") { store.wrappedValue.addQuestion(.rubric) }
            } label: {
                Label("Add question", systemImage: "plus")
            }
            .accessibilityIdentifier("decisions-add-question")
            if !store.wrappedValue.questions.isEmpty {
                Button { showsSaveApp = true } label: { Label("Save as app", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("decisions-save-app")
            }
        }
    }

    private func modelPill(_ store: DecisionsStore) -> some View {
        let model = store.selectedModel
        return ModelTitle(
            name: model?.shortName, isLoading: store.models.isLoading, brand: model.map(ModelBrand.resolve(_:)),
            identifier: "decisions-model"
        ) { showsModelPicker = true }
    }

    @ViewBuilder
    private func resultSections(_ store: DecisionsStore) -> some View {
        switch store.phase {
        case .idle:
            EmptyView()
        case .running:
            Section { ProgressView("Running") }
        case .failed(let message, let canChangeModel):
            Section {
                ErrorLabel(message)
                if canChangeModel { Button("Choose another model") { showsModelPicker = true } }
            }
        case .finished(let result):
            Section("Result") {
                Text(store.app.map { DecisionAppsLogic.resultLine($0, result: result) } ?? DecisionAppsLogic.summary(of: result))
                    .font(.title3.weight(.semibold))
                    .accessibilityIdentifier("decisions-result-line")
            }
            ForEach(result.answers) { answer in
                Section { AnswerCard(answer: answer) }
            }
            Section {
                DisclosureGroup("Details") {
                    LabeledContent("Model", value: result.model)
                    LabeledContent("Cost", value: DecisionsLogic.costText(result.cost))
                    LabeledContent("Latency", value: DecisionsLogic.latencyText(result.latency))
                    LabeledContent("Tokens", value: "\(result.inputTokens) in, \(result.outputTokens) out")
                }
            }
        }
    }
}

private enum DecisionField: Hashable {
    case state
    case prompt(QuestionDraft.ID)
    case list(QuestionDraft.ID)
}

private struct QuestionRow: View {
    @Binding var question: QuestionDraft
    var focus: FocusState<DecisionField?>.Binding
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The menu is on this line only: a long press in the text fields below selects text.
            HStack(spacing: 8) {
                Text("Question").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(role: .destructive, action: onRemove) {
                    Label("Remove question", systemImage: "trash").labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("decisions-remove-question")
            }
            .contentShape(.rect)
            .contextMenu { Button("Remove", systemImage: "trash", role: .destructive, action: onRemove) }
            Picker("Type", selection: $question.kind) {
                ForEach(QuestionDraft.Kind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            TextField("Question", text: $question.prompt, axis: .vertical)
                .focused(focus, equals: .prompt(question.id))
                .accessibilityIdentifier("decisions-question-prompt")
            if let hint = question.kind.listPrompt {
                TextField(hint, text: $question.list, axis: .vertical)
                    .focused(focus, equals: .list(question.id))
            }
            if !question.prompt.isEmpty, let problem = DecisionsLogic.problem(with: question) {
                Text(problem).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct AnswerCard: View {
    let answer: DecisionAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(answer.prompt).font(.subheadline).foregroundStyle(.secondary)
            switch answer.outcome {
            case .answered(let verdict):
                let bars = DecisionAppsLogic.bars(of: verdict)
                if let line = DecisionAppsLogic.answerLine(of: verdict) { Text(line).font(.headline) }
                ForEach(bars, id: \.label) { option in
                    ProgressView(value: option.probability) {
                        Text(option.label).fontWeight(option.label == bars.first?.label ? .semibold : .regular)
                    } currentValueLabel: {
                        Text(DecisionsLogic.percent(option.probability))
                    }
                }
                if let confidence = verdict.confidence {
                    Text("Confidence \(DecisionsLogic.percent(confidence))").font(.footnote).foregroundStyle(.secondary)
                }
            case .refused(let reason):
                Label("Declined: \(reason)", systemImage: "hand.raised")
            case .unreadable:
                Label("This answer could not be read", systemImage: "questionmark.circle")
            }
            ForEach(answer.citations, id: \.self) { citation in
                if let url = URL(string: citation), url.scheme?.hasPrefix("http") == true {
                    Link(citation, destination: url).font(.footnote)
                } else {
                    Text(citation).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

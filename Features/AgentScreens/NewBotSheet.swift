import SwiftUI

/// Makes a bot in two short steps: say what it should do, then check what the app understood. Nothing is stored before Create.
struct NewBotSheet: View {
    let onCreate: (String) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var sentence = ""
    @State private var example: BotIdeaLogic.Example?
    /// The sentence that `draft` was made from, so going back and forth keeps what was changed on the second page.
    @State private var readSentence: String?
    @State private var draft: AgentDraft
    @State private var schedule = AgentScheduleFormLogic(rule: .daily(hour: 9, minute: 0), now: .now)
    @State private var isScheduled = false
    @State private var isChecking = false
    @State private var asksToDiscard = false

    /// `draft` brings a face that no other bot has.
    init(draft: AgentDraft, onCreate: @escaping (String) -> Void) {
        self.onCreate = onCreate
        _draft = State(initialValue: draft)
    }

    private var isEmpty: Bool { sentence.allSatisfy(\.isWhitespace) }

    var body: some View {
        NavigationStack {
            Form {
                Section("What should it do for you?") {
                    TextField("Every morning, tell me…", text: $sentence, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityLabel("What should it do for you?")
                        .accessibilityIdentifier("new-bot.sentence")
                }
                Section("Or start with one of these") {
                    ForEach(BotIdeaLogic.examples) { row($0) }
                }
            }
            .accessibilityIdentifier("new-bot")
            .bottomActionBar(id: "new-bot.next", isEnabled: !isEmpty, action: check) {
                Text("Next")
            } accessory: {
                EmptyView()
            }
            .navigationTitle("New Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if isEmpty { dismiss() } else { asksToDiscard = true } }
                        .accessibilityIdentifier("new-bot.cancel")
                        .confirmationDialog("Discard this bot?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard Bot", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
            }
            .navigationDestination(isPresented: $isChecking) {
                NewBotCheckScreen(draft: $draft, schedule: $schedule, isScheduled: $isScheduled) { id in
                    onCreate(id)
                    dismiss()
                }
            }
        }
        .interactiveDismissDisabled(!isEmpty)
    }

    private func row(_ choice: BotIdeaLogic.Example) -> some View {
        Button {
            (sentence, example) = (choice.sentence, choice)
        } label: {
            ListRow(choice.name, subtitle: choice.note) { AgentIcon(choice.face.code, size: 40) }
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("new-bot.example.\(choice.name)")
    }

    private func check() {
        if sentence != readSentence {
            // An example that was rewritten is the user's own idea.
            let kept = example.flatMap { sentence == $0.sentence ? $0 : nil }
            draft = BotIdeaLogic.fill(draft, from: sentence, example: kept, besides: app.agents.faces(besides: nil).map(\.avatar))
            let rule = BotIdeaLogic.rule(in: sentence)
            isScheduled = rule != nil
            if let rule { schedule = AgentScheduleFormLogic(rule: rule, now: .now) }
            readSentence = sentence
        }
        isChecking = true
    }
}

/// What the app understood. All of it can be changed, and nothing has to be.
private struct NewBotCheckScreen: View {
    @Binding var draft: AgentDraft
    @Binding var schedule: AgentScheduleFormLogic
    @Binding var isScheduled: Bool
    let onCreate: (String) -> Void

    @Environment(AppState.self) private var app
    @State private var failure: String?

    var body: some View {
        Form {
            AgentIdentitySections(draft: $draft, agentID: nil)
            Section {
                Picker("Repeat", selection: kind) {
                    Text("Only when I ask").tag(AgentScheduleFormLogic.Kind?.none)
                    ForEach(AgentScheduleFormLogic.Kind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(AgentScheduleFormLogic.Kind?.some(kind))
                    }
                }
                .accessibilityIdentifier("new-bot.repeat")
                if isScheduled { AgentScheduleTimeRows(form: $schedule) }
            } header: {
                Text("When should it run?")
            } footer: {
                Text(meaning).accessibilityIdentifier("new-bot.meaning")
            }
            AgentOptionsRow(draft: $draft, isNew: true)
        }
        .accessibilityIdentifier("new-bot-check")
        .bottomActionBar(id: "new-bot.create", isEnabled: AgentFormLogic.canSave(draft), action: create) {
            Text("Create Bot")
        } accessory: {
            Text("Nothing runs until you tap Create Bot.").font(.subheadline).foregroundStyle(.secondary)
        }
        .navigationTitle("Check Your Bot")
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert($failure)
    }

    /// Nil is a bot without a schedule. The time stays, for the case that one is chosen again.
    private var kind: Binding<AgentScheduleFormLogic.Kind?> {
        Binding(
            get: { isScheduled ? schedule.kind : nil },
            set: {
                isScheduled = $0 != nil
                if let kind = $0 { schedule.kind = kind }
            })
    }

    private var meaning: String {
        guard isScheduled else { return "It runs when you write to it or tap Run Now." }
        return AgentScheduleTextLogic.meaning(schedule.rule, setup: draft.setup, modelRef: draft.modelRef)
    }

    private func create() {
        do {
            onCreate(try app.agents.create(draft, running: isScheduled ? schedule.rule : nil).id)
        } catch {
            failure = error.localizedDescription
        }
    }
}

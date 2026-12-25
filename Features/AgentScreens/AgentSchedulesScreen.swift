import SwiftUI

/// What the schedule editor is open on.
struct AgentScheduleEditing: Identifiable {
    /// Nil for a new one.
    var schedule: AgentScheduleRecord?
    var id: String { schedule?.id ?? "new" }
}

/// The schedules of a bot: a switch for each, and the editor behind its text.
struct AgentSchedulesScreen: View {
    let agentID: String

    @Environment(AppState.self) private var app
    @State private var editor: AgentScheduleEditing?
    /// A schedule that was just made. It turns on once its form is gone: only then may iOS ask about notifications.
    @State private var added: AgentScheduleRecord?
    @State private var turningOn: AgentScheduleRecord?
    @State private var deleting: AgentScheduleRecord?
    @State private var failure: String?

    var body: some View {
        let schedules = app.agents.schedules(for: agentID)
        List {
            Section {
                ForEach(schedules) { row($0) }
                if schedules.count < AgentLimits.schedules {
                    Button("Add Schedule", systemImage: "plus") { editor = AgentScheduleEditing() }
                        .accessibilityIdentifier("agent.schedules.add")
                }
            } footer: {
                Text(schedules.isEmpty
                    ? "Without a schedule the bot runs when you tap Run Now or write to it."
                    : AgentScheduleTextLogic.timingNote + " " + AgentScheduleTextLogic.missedNote)
            }
        }
        .listStyle(.insetGrouped)
        .formSwitches()
        .accessibilityIdentifier("agent-schedules")
        .task { do { try app.agents.pruneFollowUps(of: agentID) } catch { failure = error.localizedDescription } }
        .navigationTitle("When It Runs")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor, onDismiss: turnOnAdded) { editing in
            AgentScheduleSheet(agentID: agentID, schedule: editing.schedule) { added = $0 }.presentationSizing(.form)
        }
        .alert("Turn on this schedule?", isPresented: isPresented($turningOn), presenting: turningOn) { schedule in
            Button("Turn On") { attempt { try app.agents.turnOn(schedule) } }
                .accessibilityIdentifier("agent.schedule.turn-on")
            Button("Cancel", role: .cancel) {}
        } message: { schedule in
            Text(meaning(of: schedule))
        }
        .confirmationDialog(
            "Delete this schedule?", isPresented: isPresented($deleting), titleVisibility: .visible, presenting: deleting
        ) { schedule in
            Button("Delete Schedule", role: .destructive) { attempt { try app.agents.deleteSchedule(schedule) } }
                .accessibilityIdentifier("agent.schedule.delete.confirm")
            Button("Cancel", role: .cancel) {}
        }
        .failureAlert($failure)
    }

    private func isPresented(_ item: Binding<AgentScheduleRecord?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func meaning(of schedule: AgentScheduleRecord) -> String {
        guard let rule = schedule.rule, let agent = app.agents.agent(agentID) else { return AgentScheduleTextLogic.timingNote }
        return AgentScheduleTextLogic.meaning(rule, setup: agent.setup, modelRef: agent.modelRef)
    }

    private func row(_ schedule: AgentScheduleRecord) -> some View {
        let title = AgentScheduleTextLogic.title(schedule.title, prompt: schedule.prompt)
        // Nil is a rule of a newer version. It is neither edited nor switched here.
        let isReadable = schedule.rule != nil
        return HStack {
            Button { editor = AgentScheduleEditing(schedule: schedule) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(2)
                    Text(AgentScheduleTextLogic.text(schedule.rule, timeZoneID: schedule.timeZoneID))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if schedule.isPlannedByBot {
                        Label(AgentScheduleTextLogic.plannedByBot, systemImage: "sparkles")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let held = app.agents.heldText(of: schedule) {
                        Label(held, systemImage: "exclamationmark.triangle").font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!isReadable)
            .accessibilityActions { actions(schedule, isReadable: isReadable) }
            .accessibilityIdentifier("agent.schedule.\(schedule.id)")
            Toggle(title, isOn: Binding(get: { schedule.isEnabled }, set: { setEnabled($0, schedule) }))
                .labelsHidden()
                .disabled(!isReadable)
                .accessibilityIdentifier("agent.schedule.switch.\(schedule.id)")
        }
        .contextMenu { actions(schedule, isReadable: isReadable) }
    }

    @ViewBuilder private func actions(_ schedule: AgentScheduleRecord, isReadable: Bool) -> some View {
        if isReadable {
            Button("Edit", systemImage: "pencil") { editor = AgentScheduleEditing(schedule: schedule) }
            Button(
                schedule.isEnabled ? "Turn Off" : "Turn On", systemImage: schedule.isEnabled ? "pause.circle" : "play.circle"
            ) { setEnabled(!schedule.isEnabled, schedule) }
        }
        Section {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = schedule }
        }
    }

    /// Off needs no question. On says first how many runs it means, or why there would be none.
    private func setEnabled(_ isOn: Bool, _ schedule: AgentScheduleRecord) {
        guard !isOn else {
            if schedule.hasPassed(at: .now) {
                failure = AgentStoreError.timePassed.localizedDescription
            } else {
                turningOn = schedule
            }
            return
        }
        guard var draft = AgentScheduleDraft(schedule) else { return }
        draft.isEnabled = false
        attempt { try app.agents.updateSchedule(schedule, with: draft) }
    }

    private func turnOnAdded() {
        guard let schedule = added else { return }
        added = nil
        attempt { try app.agents.turnOn(schedule) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

/// The time of a schedule, for its own editor and for the form of a new bot.
struct AgentScheduleTimeRows: View {
    @Binding var form: AgentScheduleFormLogic

    var body: some View {
        switch form.kind {
        case .once:
            DatePicker("Not before", selection: $form.date, in: Date.now...)
        case .daily:
            clock
        case .weekly:
            clock
            weekdays
        case .interval:
            Stepper(
                AgentScheduleTextLogic.interval(minutes: form.minutes), value: $form.minutes,
                in: AgentScheduleFormLogic.intervals, step: 60)
                .accessibilityIdentifier("schedule-form.interval")
        }
    }

    private var clock: some View {
        DatePicker("Not before", selection: time, displayedComponents: .hourAndMinute)
            .accessibilityIdentifier("schedule-form.time")
    }

    /// The rule holds an hour and a minute, the picker a date: one day, always the same, carries them.
    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: form.hour, minute: form.minute))
                    ?? .now
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                form.hour = parts.hour ?? form.hour
                form.minute = parts.minute ?? form.minute
            })
    }

    private var weekdays: some View {
        ForEach(AgentScheduleFormLogic.weekdayOrder(), id: \.self) { day in
            let isOn = form.weekdays.contains(day)
            Button { form.toggle(day) } label: {
                HStack {
                    Text(Calendar.current.weekdaySymbols[day % 7])
                    Spacer()
                    if isOn { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
                }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("schedule-form.day.\(day)")
        }
    }
}

struct AgentScheduleSheet: View {
    let agentID: String
    let schedule: AgentScheduleRecord?
    /// Gets a new schedule, saved switched off. Whoever shows this sheet turns it on when the sheet is gone.
    let onAdd: (AgentScheduleRecord) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AgentScheduleDraft
    @State private var form: AgentScheduleFormLogic
    @State private var asksToDiscard = false
    @State private var asksToDelete = false
    @State private var failure: String?
    private let originalDraft: AgentScheduleDraft
    private let originalForm: AgentScheduleFormLogic

    init(agentID: String, schedule: AgentScheduleRecord?, onAdd: @escaping (AgentScheduleRecord) -> Void) {
        self.agentID = agentID
        self.schedule = schedule
        self.onAdd = onAdd
        originalDraft = schedule.flatMap { AgentScheduleDraft($0) } ?? AgentScheduleDraft()
        originalForm = AgentScheduleFormLogic(rule: originalDraft.rule, now: .now)
        _draft = State(initialValue: originalDraft)
        _form = State(initialValue: originalForm)
    }

    private var hasChanges: Bool { draft != originalDraft || form.rule != originalForm.rule }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (optional)", text: $draft.title)
                        .accessibilityIdentifier("schedule-form.title")
                    TextField("What to do", text: $draft.prompt, axis: .vertical)
                        .lineLimit(2...8)
                        .accessibilityIdentifier("schedule-form.prompt")
                } footer: {
                    Text("The bot gets this message when the schedule is due.")
                }
                Section {
                    Picker("Repeat", selection: $form.kind) {
                        ForEach(AgentScheduleFormLogic.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("schedule-form.kind")
                    AgentScheduleTimeRows(form: $form)
                } footer: {
                    Text(meaning + " " + AgentScheduleTextLogic.missedNote).accessibilityIdentifier("schedule-form.meaning")
                }
                if draft.timeZoneID != TimeZone.current.identifier { timeZoneSection }
                if let schedule { deleteSection(schedule) }
            }
            .accessibilityIdentifier("schedule-form")
            .navigationTitle(schedule == nil ? "New Schedule" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if hasChanges { asksToDiscard = true } else { dismiss() } }
                        .accessibilityIdentifier("schedule-form.cancel")
                        .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard Changes", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled(draft.prompt.allSatisfy(\.isWhitespace))
                        .accessibilityIdentifier("schedule-form.save")
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .failureAlert($failure)
    }

    private var meaning: String {
        guard let agent = app.agents.agent(agentID) else { return AgentScheduleTextLogic.timingNote }
        return AgentScheduleTextLogic.meaning(form.rule, setup: agent.setup, modelRef: agent.modelRef)
    }

    private var timeZoneSection: some View {
        Section {
            LabeledContent("Time zone", value: AgentScheduleTextLogic.place(draft.timeZoneID))
            Button("Use This Device's Time Zone") { draft.timeZoneID = TimeZone.current.identifier }
        }
    }

    private func deleteSection(_ schedule: AgentScheduleRecord) -> some View {
        Section {
            Button("Delete Schedule", role: .destructive) { asksToDelete = true }
                .accessibilityIdentifier("schedule-form.delete")
                .confirmationDialog("Delete this schedule?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    Button("Delete Schedule", role: .destructive) { delete(schedule) }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }

    private func delete(_ schedule: AgentScheduleRecord) {
        do {
            try app.agents.deleteSchedule(schedule)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func save() {
        draft.rule = form.rule
        do {
            if let schedule {
                try app.agents.updateSchedule(schedule, with: draft)
            } else {
                draft.isEnabled = false
                onAdd(try app.agents.addSchedule(draft, for: agentID))
            }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

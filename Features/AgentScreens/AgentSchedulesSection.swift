import SwiftUI

/// What the schedule editor is open on.
struct AgentScheduleEditing: Identifiable {
    /// Nil for a new one.
    var schedule: AgentScheduleRecord?
    var id: String { schedule?.id ?? "new" }
}

/// The schedules of an agent on its page: a switch for each, and the editor behind its text. The page presents the editor,
/// because no row of this section is always there.
struct AgentSchedulesSection: View {
    let agentID: String
    @Binding var editor: AgentScheduleEditing?
    @Binding var failure: String?
    @Environment(AppState.self) private var app

    var body: some View {
        let schedules = app.agents.schedules(for: agentID)
        Section {
            ForEach(schedules) { row($0) }
            if schedules.count < AgentLimits.schedules {
                Button("Add Schedule", systemImage: "plus") { editor = AgentScheduleEditing() }
                    .accessibilityIdentifier("agent.schedules.add")
            }
        } header: {
            Text("Schedules")
        } footer: {
            if !schedules.isEmpty { Text(AgentScheduleTextLogic.timingNote + " " + AgentScheduleTextLogic.missedNote) }
        }
    }

    private func row(_ schedule: AgentScheduleRecord) -> some View {
        let title = AgentScheduleTextLogic.title(schedule.title, prompt: schedule.prompt)
        let draft = AgentScheduleDraft(schedule)
        return HStack {
            Button { editor = AgentScheduleEditing(schedule: schedule) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(2)
                    Text(AgentScheduleTextLogic.text(schedule.rule, timeZoneID: schedule.timeZoneID))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let held = app.agents.heldText(of: schedule) {
                        Label(held, systemImage: "exclamationmark.triangle").font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(draft == nil)
            .accessibilityIdentifier("agent.schedule.\(schedule.id)")
            Toggle(title, isOn: Binding(get: { schedule.isEnabled }, set: { setEnabled($0, schedule, draft) }))
                .labelsHidden()
                .disabled(draft == nil)
                .accessibilityIdentifier("agent.schedule.switch.\(schedule.id)")
        }
        .swipeActions {
            Button(role: .destructive) { attempt { try app.agents.deleteSchedule(schedule) } } label: {
                Label("Delete", systemImage: "trash")
            }
            .destructiveSwipe()
        }
    }

    private func setEnabled(_ isOn: Bool, _ schedule: AgentScheduleRecord, _ draft: AgentScheduleDraft?) {
        guard var draft else { return }
        draft.isEnabled = isOn
        attempt { try app.agents.updateSchedule(schedule, with: draft) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
    }
}

struct AgentScheduleSheet: View {
    let agentID: String
    let schedule: AgentScheduleRecord?

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AgentScheduleDraft
    @State private var form: AgentScheduleFormLogic
    @State private var failure: String?

    init(agentID: String, schedule: AgentScheduleRecord?) {
        self.agentID = agentID
        self.schedule = schedule
        let draft = schedule.flatMap { AgentScheduleDraft($0) } ?? AgentScheduleDraft()
        _draft = State(initialValue: draft)
        _form = State(initialValue: AgentScheduleFormLogic(rule: draft.rule, now: .now))
    }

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
                    Text("The agent gets this message when the schedule is due.")
                }
                Section {
                    Picker("Repeat", selection: $form.kind) {
                        ForEach(AgentScheduleFormLogic.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("schedule-form.kind")
                    timeRows
                } footer: {
                    Text(AgentScheduleTextLogic.timingNote + " " + AgentScheduleTextLogic.missedNote)
                }
                if form.kind == .weekly { weekdaySection }
                if draft.timeZoneID != TimeZone.current.identifier { timeZoneSection }
            }
            .accessibilityIdentifier("schedule-form")
            .navigationTitle(schedule == nil ? "New Schedule" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("schedule-form.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { save() }
                        .disabled(draft.prompt.allSatisfy(\.isWhitespace))
                        .accessibilityIdentifier("schedule-form.save")
                }
            }
        }
        .failureAlert($failure)
    }

    @ViewBuilder private var timeRows: some View {
        switch form.kind {
        case .once:
            DatePicker("Not before", selection: $form.date, in: Date.now...)
        case .daily, .weekly:
            DatePicker("Not before", selection: time, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("schedule-form.time")
        case .interval:
            Stepper(
                AgentScheduleTextLogic.interval(minutes: form.minutes), value: $form.minutes,
                in: AgentScheduleFormLogic.intervals, step: 60)
                .accessibilityIdentifier("schedule-form.interval")
        }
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

    private var weekdaySection: some View {
        Section("Days") {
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

    private var timeZoneSection: some View {
        Section {
            LabeledContent("Time zone", value: AgentScheduleTextLogic.place(draft.timeZoneID))
            Button("Use This Device's Time Zone") { draft.timeZoneID = TimeZone.current.identifier }
        }
    }

    private func save() {
        draft.rule = form.rule
        do {
            if let schedule {
                try app.agents.updateSchedule(schedule, with: draft)
            } else {
                try app.agents.addSchedule(draft, for: agentID)
            }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

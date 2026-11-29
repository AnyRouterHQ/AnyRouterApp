import AlarmKit
import SwiftUI

/// AlarmKit behind `AlarmScheduling`: an alert with the system's Stop and no countdown, so it needs no Live Activity.
struct AlarmKitScheduler: AlarmScheduling {
    func schedule(_ plan: AlarmPlan, id: UUID) async throws {
        let schedule: Alarm.Schedule
        switch plan.rings {
        case .once(let date):
            schedule = .fixed(date)
        case .weekly(let hour, let minute, let days):
            schedule = .relative(Alarm.Schedule.Relative(time: Alarm.Schedule.Relative.Time(hour: hour, minute: minute), repeats: .weekly(days)))
        }
        let title = LocalizedStringResource(stringLiteral: plan.label.isEmpty ? "Alarm" : plan.label)
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title)
        } else {
            alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"))
        }
        let attributes = AlarmAttributes<ChatAlarmMetadata>(presentation: AlarmPresentation(alert: alert), tintColor: .accentColor)
        let configuration = AlarmManager.AlarmConfiguration<ChatAlarmMetadata>.alarm(schedule: schedule, attributes: attributes)
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw AlarmSchedulingError.tooMany
        }
    }

    func scheduledIDs() throws -> Set<UUID> {
        Set(try AlarmManager.shared.alarms.map(\.id))
    }

    func cancel(_ id: UUID) throws {
        try AlarmManager.shared.cancel(id: id)
    }
}

/// AlarmKit's attributes need a metadata type; these alarms carry none.
struct ChatAlarmMetadata: AlarmMetadata {}

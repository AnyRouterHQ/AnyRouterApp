import Foundation

/// Device data a built-in tool may use only after iOS allows the app (device tools D1).
enum DevicePermission: String, Sendable, CaseIterable {
    case calendar, reminders, contacts, photos, alarms, files

    enum Status: Sendable, Equatable {
        case notDetermined, granted, denied, restricted
    }

    /// What the approval card says before the system asks.
    var askSentence: String { "AnyRouter wants to \(purpose) to answer this." }

    /// What the model and the row read when the access is off or restricted.
    var deniedSentence: String { "AnyRouter is not allowed to \(purpose). The user can change this in Settings." }

    private var purpose: String {
        switch self {
        case .calendar: "use your calendar"
        case .reminders: "use your reminders"
        case .contacts: "use your contacts"
        case .photos: "use your photos"
        case .alarms: "set alarms"
        case .files: "search the files your chats saved"
        }
    }
}

/// The system side of the permissions, so tests use a fake.
protocol DevicePermissionSystem: Sendable {
    func status(of permission: DevicePermission) -> DevicePermission.Status
    /// Shows the system prompt and answers what the user chose.
    func request(_ permission: DevicePermission) async -> DevicePermission.Status
}

/// Asks for each kind once at a time: calls of one round that need the same access share one card and one system prompt.
actor DevicePermissionBroker {
    private let system: any DevicePermissionSystem
    private var asking: [DevicePermission: Task<DevicePermission.Status, Never>] = [:]

    init(system: any DevicePermissionSystem) {
        self.system = system
    }

    /// The access, after asking when the system has not asked yet. `ask` shows the app's card first; when it answers
    /// false the system is not asked and the status stays `notDetermined`.
    func status(of permission: DevicePermission, ask: @escaping @Sendable () async -> Bool) async -> DevicePermission.Status {
        let now = system.status(of: permission)
        guard now == .notDetermined else { return now }
        let task: Task<DevicePermission.Status, Never>
        if let running = asking[permission] {
            task = running
        } else {
            let system = self.system
            task = Task {
                guard await ask() else { return .notDetermined }
                return await system.request(permission)
            }
            asking[permission] = task
        }
        // Stop reaches the card through the shared task, so the card goes away.
        let status = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if asking[permission] == task { asking[permission] = nil }
        return status
    }
}

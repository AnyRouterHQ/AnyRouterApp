import Foundation
import Observation
import UserNotifications

@MainActor
final class SystemAgentNotifier: AgentNotifying {
    /// Also read where iOS reports a tap, which is not on the main actor.
    nonisolated static let agentKey = "agent"

    func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Best effort: without the user's permission iOS shows nothing, and the app still runs what is due when it opens.
    func show(_ note: AgentNote) {
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.sound = note.isQuiet ? nil : .default
        content.interruptionLevel = note.isQuiet ? .passive : .active
        content.threadIdentifier = note.agentID
        content.userInfo = [Self.agentKey: note.agentID]
        let trigger = note.date.map {
            UNTimeIntervalNotificationTrigger(timeInterval: max($0.timeIntervalSinceNow, 1), repeats: false)
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: note.id, content: content, trigger: trigger))
    }

    func remove(planned: Set<String>, shown: Set<String>) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Array(planned))
        center.removeDeliveredNotifications(withIdentifiers: Array(shown))
    }
}

/// The agent whose notification was tapped, kept until a window can open its chat.
@MainActor @Observable
final class AgentNoteMailbox {
    static let shared = AgentNoteMailbox()

    private(set) var agentID: String?

    func post(_ agentID: String) { self.agentID = agentID }

    /// Nothing while no window is in front, and nothing as long as agents are hidden.
    func take(isActive: Bool, isShown: Bool = AgentsEntry.isShown) -> String? {
        guard isShown, isActive else { return nil }
        defer { agentID = nil }
        return agentID
    }
}

/// iOS holds the delegate weakly and may call it before a window exists.
final class AgentNoteDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = AgentNoteDelegate()

    /// While the app is open it starts a due run itself, so only a question is worth a banner.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(AgentWakeLogic.isWaitingNote(notification.request.identifier) ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let agentID = response.notification.request.content.userInfo[SystemAgentNotifier.agentKey] as? String {
            Task { @MainActor in AgentNoteMailbox.shared.post(agentID) }
        }
        completionHandler()
    }
}

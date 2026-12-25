import UIKit
import UserNotifications

/// Receives what the system sends outside a window: the background URLSession wake-up, so local model downloads can finish
/// after relaunch, tapped notifications, and background time for agents.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    private static var pendingCompletion: (() -> Void)?

    /// Both have to be in place before the launch ends: iOS may have launched the app for a tapped notification or for
    /// background time.
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // The system's Find takes Command F from "Find Chats" (`ShellCommands`), so the shortcut did nothing.
        let menu = UIMainMenuSystem.Configuration()
        menu.findingPreference = .removed
        UIMainMenuSystem.shared.setBuildConfiguration(menu)
        if AgentsEntry.isShown {
            UNUserNotificationCenter.current().delegate = AgentNoteDelegate.shared
            AgentBackgroundTask.registerAll()
        }
        return true
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Self.pendingCompletion = completionHandler
    }

    static func finishBackgroundEvents() {
        pendingCompletion?()
        pendingCompletion = nil
    }
}

import SwiftUI

/// Whether coming to the foreground should reload the cloud model list.
enum CloudListRefresh {
    /// A return to the foreground while signed in. The launch `.active` is not a return: `launchHandled` is still false.
    static func shouldRefresh(phase: ScenePhase, launchHandled: Bool, signedIn: Bool) -> Bool {
        phase == .active && launchHandled && signedIn
    }
}

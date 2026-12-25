import Observation

/// What is open in Apps. The window holds it for the Apps tab and the iPad's Apps area, so a chat that is picked, or
/// opened by a notification, does not drop an unfinished Extract or Paper. Going back out of an app drops it,
/// and each opening starts new, with the reader and the model that were chosen last.
@MainActor @Observable
final class OpenApps {
    var path: [AppsRoute] = [] {
        didSet {
            if oldValue.contains(.extract) != path.contains(.extract) { extract = ExtractSession() }
            if oldValue.contains(.paper) != path.contains(.paper) { paper = PaperSession() }
            if let started, !path.contains(started) { self.started = nil }
        }
    }
    private(set) var extract = ExtractSession()
    private(set) var paper = PaperSession()
    /// The decision whose form was reset as it opened. Coming back to it must not reset it again.
    var started: AppsRoute?
}

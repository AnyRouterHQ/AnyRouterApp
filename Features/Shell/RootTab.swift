import Foundation

/// The symbols of the places in the tab bar, the channels panel and the iPad sidebar.
enum ShellSymbol {
    static let chat = "bubble.left"
    static let tasks = "checklist"
    static let make = "sparkles"
    static let running = "waveform.path.ecg"
    static let bots = "face.smiling"
    static let apps = "square.grid.2x2"
    static let archived = "archivebox"
    static let settings = "gearshape"
    static let artifacts = "square.stack.3d.up"
}

/// The tabs of the compact root: the iPhone, and an iPad window narrow enough to take its layout.
/// Search, Bots, Apps and Settings are in the channels panel, which opens from the top left of Chat.
enum RootTab: String, CaseIterable, Hashable, Sendable {
    case chats, tasks, make, running

    var title: String {
        switch self {
        case .chats: "Chat"
        case .tasks: "Tasks"
        case .make: "Make"
        case .running: "Running"
        }
    }

    var systemImage: String {
        switch self {
        case .chats: ShellSymbol.chat
        case .tasks: ShellSymbol.tasks
        case .make: ShellSymbol.make
        case .running: ShellSymbol.running
        }
    }
}

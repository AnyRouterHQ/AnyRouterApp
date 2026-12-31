import Foundation

/// The symbols of the places that used to be tabs and now live in the root menu or the iPad sidebar.
enum ShellSymbol {
    static let chat = "bubble.left.and.bubble.right"
    static let everything = "bubbles.and.sparkles"
    static let tasks = "checklist"
    static let make = "sparkles"
    static let search = "magnifyingglass"
    static let bots = "face.smiling"
    static let apps = "square.grid.2x2"
    static let settings = "gearshape"
    static let artifacts = "square.stack.3d.up"
}

/// The tabs of the compact root: the iPhone, and an iPad window narrow enough to take its layout.
/// Like a proactive agent app: Chat, Tasks and Make along the bottom, with Search beside them, and
/// Bots, Apps and Settings in the top menu.
enum RootTab: String, CaseIterable, Hashable, Sendable {
    case chats, tasks, make, search

    var title: String {
        switch self {
        case .chats: "Chat"
        case .tasks: "Tasks"
        case .make: "Make"
        case .search: "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .chats: ShellSymbol.chat
        case .tasks: ShellSymbol.tasks
        case .make: ShellSymbol.make
        case .search: ShellSymbol.search
        }
    }
}

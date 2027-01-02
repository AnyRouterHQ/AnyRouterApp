import Foundation

/// The areas an iPad window shows beside its sidebar, in place of the chat. On iPhone Tasks, Make (Artifacts) and Running
/// are tabs, and the other two open from the channels panel.
enum PadArea: Hashable, Sendable {
    case bots, tasks, running, apps, artifacts

    init?(tab: RootTab) {
        switch tab {
        case .tasks: self = .tasks
        case .make: self = .artifacts
        case .running: self = .running
        case .chats: return nil
        }
    }

    /// The compact tab that takes over when a wide window gets narrow. Bots and Apps have no tab there,
    /// so the sheet that was beside the sidebar stays open over the chat.
    var tab: RootTab {
        switch self {
        case .bots, .apps: .chats
        case .tasks: .tasks
        case .running: .running
        case .artifacts: .make
        }
    }
}

/// What a row of the iPad sidebar opens. The row of what is open is highlighted.
enum SidebarItem: Hashable, Sendable {
    case area(PadArea), chat(UUID)
}

enum PadLayoutLogic {
    /// Below this width the sidebar and a readable chat do not fit side by side.
    static let sideBySideWidth: CGFloat = 1000

    /// The window starts with the chat alone, and its sidebar closes on a pick: an upright iPad, and a window of Split View
    /// or Stage Manager that is not wide enough for both.
    static func isNarrow(_ size: CGSize) -> Bool {
        size.width < size.height || size.width < sideBySideWidth
    }
}

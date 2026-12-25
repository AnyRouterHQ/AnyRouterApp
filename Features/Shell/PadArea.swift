import Foundation

/// The areas an iPad window shows beside its sidebar, in place of the chat. On iPhone they are tabs, and Artifacts is a row
/// of Apps.
enum PadArea: Hashable, Sendable {
    case bots, apps, artifacts, models

    init?(tab: RootTab) {
        switch tab {
        case .bots: self = .bots
        case .apps: self = .apps
        case .models: self = .models
        case .chats, .settings: return nil
        }
    }

    var tab: RootTab {
        switch self {
        case .bots: .bots
        case .apps, .artifacts: .apps
        case .models: .models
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

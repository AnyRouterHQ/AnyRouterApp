import Foundation

/// The five tabs of the compact root: the iPhone, and an iPad window narrow enough to take its layout.
enum RootTab: String, CaseIterable, Hashable, Sendable {
    case chats, bots, apps, models, settings

    var title: String {
        switch self {
        case .chats: "Chats"
        case .bots: "Bots"
        case .apps: "Apps"
        case .models: "Models"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .chats: "bubble.left.and.bubble.right"
        case .bots: "wand.and.stars"
        case .apps: "square.grid.2x2"
        case .models: "cpu"
        case .settings: "gearshape"
        }
    }
}

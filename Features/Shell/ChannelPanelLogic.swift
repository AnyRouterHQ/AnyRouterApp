import CoreGraphics
import Foundation

enum ChannelPanelLogic {
    /// The screen moves this far aside.
    static let width: CGFloat = 318
    /// What stays in sight of the screen, wide enough to tap.
    static let edge: CGFloat = 56

    /// On a small iPhone the panel gives way, not the edge.
    static func width(in screen: CGFloat) -> CGFloat { max(0, min(width, screen - edge)) }

    /// The line of Everything. `waiting` counts the bots and channels that need an answer.
    static func everythingLine(waiting: Int) -> String {
        switch waiting {
        case 0: String(localized: "Your main chat")
        case 1: String(localized: "1 bot needs you")
        default: String(localized: "\(waiting) bots need you")
        }
    }
}

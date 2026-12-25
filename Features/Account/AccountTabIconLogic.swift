import Foundation

/// What stands for the account on the Settings tab.
enum AccountTabIconLogic {
    enum Icon: Hashable, Sendable {
        case gear
        case person(initials: String, picture: URL?)
    }

    /// The gear also until AnyRouter has said whose account it is: made-up initials would be somebody else's.
    static func icon(_ state: AccountState, _ summary: AccountSummary?) -> Icon {
        guard state != .signedOut, let summary else { return .gear }
        return .person(initials: summary.initials, picture: summary.avatarURL)
    }
}

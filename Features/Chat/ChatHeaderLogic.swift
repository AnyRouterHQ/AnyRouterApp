import Foundation

enum ChatHeaderLogic {
    /// Where the model of a bot's chat runs, as the small mark after the bot's name.
    enum ModelPlace: Equatable {
        case device, cloud

        init(_ source: ModelSource) { self = source == .anyrouter ? .cloud : .device }

        var symbol: String { self == .cloud ? "cloud" : "iphone" }

        var text: String { self == .cloud ? String(localized: "Runs in the cloud") : String(localized: "Runs on this device") }
    }

    /// The chat's title once it has a reply; before that the title is only the first message's words or "New chat".
    /// Nil leaves the model name alone in the bar.
    static func title(_ threadTitle: String?, hasReply: Bool) -> String? {
        guard hasReply, let title = threadTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }
}

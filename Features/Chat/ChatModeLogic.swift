import Foundation

/// The line under the empty chat's Chat / Task switch: what the selected mode does.
enum ChatModeLogic {
    static func caption(isTask: Bool) -> String {
        isTask ? "Can search, read pages and work in steps" : "Answers in one reply"
    }
}

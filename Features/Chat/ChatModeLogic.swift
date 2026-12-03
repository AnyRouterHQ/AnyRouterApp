import Foundation

enum ChatModeLogic {
    static func caption(isTask: Bool) -> String {
        isTask ? "Can search, read pages and work in steps" : "Answers in one reply"
    }
}

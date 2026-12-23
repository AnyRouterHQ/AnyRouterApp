import Foundation

enum ChatModeLogic {
    static let heading = "How it answers"

    static func title(isTask: Bool) -> String { isTask ? "Task" : "Chat" }

    static func caption(isTask: Bool) -> String { isTask ? "Searches, reads, works in steps" : "One reply, no tools" }

    static func symbol(isTask: Bool) -> String { isTask ? "checklist" : "text.bubble" }
}

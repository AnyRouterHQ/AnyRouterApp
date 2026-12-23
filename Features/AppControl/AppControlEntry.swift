/// Everything of "ask the app to change itself" that a user can reach asks `isShown`.
enum AppControlEntry {
    static let isReleased = false
    static var isShown: Bool { isReleased || DemoData.isEnabled }
}

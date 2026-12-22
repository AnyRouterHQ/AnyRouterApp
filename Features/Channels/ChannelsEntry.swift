/// Everything of channels that a user can reach asks `isShown`.
enum ChannelsEntry {
    static let isReleased = false
    static var isShown: Bool { isReleased || DemoData.isEnabled }
}

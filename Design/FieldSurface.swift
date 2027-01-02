import SwiftUI

extension View {
    /// The glass of a field that floats over a list, in a chat and on Tasks, Make and Running. One line is a capsule; more
    /// lines keep the same corners. Glass and not a card: a card has the color of a grouped list, so the field vanished on it.
    func fieldSurface(radius: CGFloat = ARTheme.radiusXL) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return glassEffect(.regular.interactive(), in: shape).contentShape(shape)
    }
}

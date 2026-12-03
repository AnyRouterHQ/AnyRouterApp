import SwiftUI

extension View {
    /// An inline card inside a scroll view (a tool approval, a queued message, a file, a code block). A custom surface
    /// because the system has no card for content outside a List or Form: grouped rows are full width and tied to a list.
    /// One radius and one fill, so every card in a chat looks the same. Padding stays with the caller.
    func cardSurface() -> some View {
        background(Color(.secondarySystemBackground), in: .rect(cornerRadius: ARTheme.radiusLarge))
    }
}

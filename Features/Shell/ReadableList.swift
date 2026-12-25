import SwiftUI

enum ReadableListLogic {
    /// The list of an area is a column of this width in the middle.
    static let listWidth: CGFloat = 640

    /// The margin on each side of a list, nil where the system's own is enough.
    static func listMargin(in width: CGFloat) -> CGFloat? {
        width > listWidth ? (width - listWidth) / 2 : nil
    }
}

extension View {
    /// Goes right on the `List` of an area, so the pages and sheets it opens keep their own width.
    func readableList() -> some View { modifier(ReadableList()) }
}

private struct ReadableList: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, ReadableListLogic.listMargin(in: width), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

import SwiftUI

enum ReadableListLogic {
    /// The list of an area is a column of this width in the middle.
    static let listWidth: CGFloat = 640

    /// The margin on each side of a list, nil where it would be smaller than the system's own.
    static func listMargin(in width: CGFloat) -> CGFloat? {
        let margin = (width - listWidth) / 2
        return margin > 20 ? margin : nil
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

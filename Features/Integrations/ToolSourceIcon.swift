import SwiftUI

struct ToolSourceIcon: View {
    let icon: ToolSource.Icon
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 20

    var body: some View {
        Group {
            switch icon {
            case .symbol(let name):
                // Fitted like the logos, so a wide symbol takes the same 20 pt tile as a narrow one and the titles line up.
                Image(systemName: name).resizable().scaledToFit()
            case .asset(let name):
                Image(name).resizable().renderingMode(.template).scaledToFit()
            }
        }
        .frame(width: size, height: size)
    }
}

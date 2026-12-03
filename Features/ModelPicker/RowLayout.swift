import SwiftUI

struct RowLayout: Equatable {
    var isStacked: Bool
    var titleLineLimit: Int?
    var detailLineLimit: Int?

    static let compact = RowLayout(isStacked: false, titleLineLimit: 1, detailLineLimit: 1)
    static let stacked = RowLayout(isStacked: true, titleLineLimit: nil, detailLineLimit: nil)

    static func make(_ size: DynamicTypeSize) -> RowLayout {
        size.isAccessibilitySize ? .stacked : .compact
    }
}

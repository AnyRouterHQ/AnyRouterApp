import SwiftUI

struct TraceRow<Icon: View, Title: View>: View {
    let status: TraceStatus?
    let isExpanded: Bool
    let icon: Icon
    let title: Title

    init(status: TraceStatus? = nil, isExpanded: Bool, @ViewBuilder icon: () -> Icon, @ViewBuilder title: () -> Title) {
        self.status = status
        self.isExpanded = isExpanded
        self.icon = icon()
        self.title = title()
    }

    var body: some View {
        HStack(spacing: TraceRowMetrics.spacing) {
            // A minimum: at large text the symbol is wider and was drawn over the title.
            icon.frame(minWidth: TraceRowMetrics.symbolWidth).fixedSize()
            title
            Spacer(minLength: 8)
            if let status { TraceStatusGlyph(status: status) }
            Image(systemName: "chevron.right")
                .font(.footnote)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .font(.footnote)
        .foregroundStyle(ARPalette.quiet)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

extension TraceRow where Icon == Image {
    init(symbol: String, status: TraceStatus? = nil, isExpanded: Bool, @ViewBuilder title: () -> Title) {
        self.init(status: status, isExpanded: isExpanded, icon: { Image(systemName: symbol) }, title: title)
    }
}

struct TraceStatusGlyph: View {
    let status: TraceStatus

    var body: some View {
        Group {
            switch status {
            case .running: ProgressView().controlSize(.small)
            case .awaitingApproval: Image(systemName: "clock.badge.questionmark").foregroundStyle(ARPalette.deep(.orange))
            case .done: Image(systemName: "checkmark.circle")
            // Quiet: the run goes on after a call that failed. A reply that failed says so on its own.
            case .failed: Image(systemName: "exclamationmark.circle")
            case .denied: Image(systemName: "hand.raised")
            case .cancelled: Image(systemName: "xmark.circle")
            }
        }
        .accessibilityLabel(status.accessibilityText)
    }
}

enum TraceRowMetrics {
    static let symbolWidth: CGFloat = 22
    static let spacing: CGFloat = 8
    static let contentInset: CGFloat = symbolWidth + spacing
}

import SwiftUI

/// A face, a name and what goes on there: a row of the channels panel and of Running.
struct ChannelRow<Face: View>: View {
    let name: String
    let line: String
    var needsYou = false
    @ViewBuilder let face: Face

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            // At accessibility sizes the text needs the whole width.
            if !typeSize.isAccessibilitySize { face }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).lineLimit(typeSize > .large ? nil : 1)
                Text(line)
                    .font(needsYou ? .subheadline.weight(.semibold) : .subheadline)
                    .foregroundStyle(needsYou ? Color.primary : ARPalette.quiet)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

/// Everything is not a bot: its face has no color, so none of theirs is taken.
struct EverythingFace: View {
    let size: CGFloat

    var body: some View { BotAvatarView(BotAvatar(.round, .graphite), size: size, isStill: true, isOneColor: true).accessibilityHidden(true) }
}

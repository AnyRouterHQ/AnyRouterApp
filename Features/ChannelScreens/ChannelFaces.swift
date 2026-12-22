import SwiftUI

/// The face of a bot by its id. A bot that was deleted keeps the standard face of its id, at rest.
struct ChannelBotFace: View {
    let id: String
    let size: CGFloat
    var isStill = false
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            if let bot = app.agents.agent(id) {
                AgentFace(agent: bot, size: size, isStill: isStill)
            } else {
                AgentIcon(nil, id: id, size: size)
            }
        }
        // Its name is always next to it.
        .accessibilityHidden(true)
    }
}

/// The bots of a channel as one picture, as Messages shows a group. The faces overlap, the lead is in front.
struct ChannelFaces: View {
    let ids: [String]
    /// The width of the picture, whatever the number of faces.
    let size: CGFloat

    private static let shown = 3

    var body: some View {
        let ids = Array(ids.prefix(Self.shown))
        let face = ids.count < 2 ? size : size * 0.62
        ZStack {
            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                ChannelBotFace(id: id, size: face, isStill: true)
                    .offset(offset(of: index, count: ids.count, by: (size - face) / 2))
                    .zIndex(Double(ids.count - index))
            }
        }
        // An offset takes no room of its own.
        .padding((size - face) / 2)
        .accessibilityHidden(true)
    }

    /// Two stand on a diagonal, three in a triangle.
    private func offset(of index: Int, count: Int, by step: CGFloat) -> CGSize {
        switch (count, index) {
        case (...1, _): .zero
        case (2, 0): CGSize(width: -step, height: -step)
        case (2, _): CGSize(width: step, height: step)
        case (_, 0): CGSize(width: 0, height: -step)
        case (_, 1): CGSize(width: -step, height: step)
        default: CGSize(width: step, height: step)
        }
    }
}

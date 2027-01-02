import SwiftUI

/// A bot's face. Drawn by hand, because the system has no face that shows what a bot does; the marks are SF Symbols.
struct BotAvatarView: View {
    private let avatar: BotAvatar
    private let mood: BotMood
    private let isStill: Bool
    private let isOneColor: Bool
    private let size: CGFloat
    @ScaledMetric private var scaledSize: CGFloat
    @State private var isOnScreen = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase

    /// `isStill` keeps a busy face from moving, for lists with many. `isOneColor` draws it in black and white, as
    /// Increase Contrast does.
    init(_ avatar: BotAvatar, mood: BotMood = .idle, size: CGFloat, isStill: Bool = false, isOneColor: Bool = false) {
        self.avatar = avatar
        self.mood = mood
        self.size = size
        self.isStill = isStill
        self.isOneColor = isOneColor
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    /// Grows with the text, but a face twice its size would push the text out of its row.
    private var side: CGFloat { min(scaledSize, size * 1.5) }
    private var isFlat: Bool { isOneColor || contrast == .increased }
    private var moves: Bool {
        mood.isBusy && isOnScreen && !isStill && !reducesMotion && scenePhase == .active
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private var color: Color {
        isFlat ? Color(.label) : ARPalette.rgb(scheme == .dark ? avatar.color.values.dark : avatar.color.values.light)
    }

    var body: some View {
        let mark = self.mark
        ZStack {
            ZStack {
                AvatarLayer(drawing: outline(around: mark)).fill(color)
                eyes
            }
            .compositingGroup()
            .opacity(mood == .asleep && !isFlat ? 0.45 : 1)
            if let mark {
                Image(systemName: mark.symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(mark.ink)
                    .frame(width: markSide * 0.56, height: markSide * 0.56)
                    .frame(width: markSide, height: markSide)
                    .background(mark.fill, in: .circle)
                    .position(mark.middle)
            }
        }
        .frame(width: side, height: side)
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mood.word)
        .accessibilityAddTraits(.isImage)
    }

    /// The body with a gap around the mark that shows whatever is behind the face. Cut from the path: a hole made with a blend
    /// mode took the whole face with it in a navigation bar.
    private func outline(around mark: Mark?) -> Path {
        let body = AvatarDrawing.outline(avatar.body)
        guard let mark else { return body }
        let unit = side / AvatarDrawing.side, gap = (markSide + 4) / unit
        let corner = CGPoint(x: mark.middle.x / unit - gap / 2, y: mark.middle.y / unit - gap / 2)
        return body.subtracting(Path(ellipseIn: CGRect(origin: corner, size: CGSize(width: gap, height: gap))))
    }

    // MARK: - Eyes

    @ViewBuilder private var eyes: some View {
        if moves {
            PhaseAnimator([false, true]) { drawnEyes(moved: $0) } animation: { _ in .easeInOut(duration: mood == .talking ? 0.35 : 0.9) }
        } else {
            drawnEyes(moved: false)
        }
    }

    private func drawnEyes(moved: Bool) -> some View {
        let place = avatar.body.eyePlace, unit = side / AvatarDrawing.side
        let glance: CGFloat = mood == .thinking ? -10 : mood == .working ? 4 : 0
        let ink = isFlat ? Color(.systemBackground) : .white
        return ZStack {
            AvatarLayer(drawing: AvatarDrawing.eyes(avatar.eyes, in: avatar.body, mood: mood))
                .fill(ink)
                .offset(x: moved ? glance * unit : 0)
                .scaleEffect(moved && mood == .listening ? 0.88 : 1, anchor: anchor(CGPoint(x: place.x, y: place.y)))
            if mood == .talking {
                AvatarLayer(drawing: AvatarDrawing.mouth(in: avatar.body))
                    .fill(ink)
                    .scaleEffect(x: 1, y: moved ? 0.5 : 1, anchor: anchor(AvatarDrawing.mouthMiddle(in: avatar.body)))
            }
        }
    }

    private func anchor(_ point: CGPoint) -> UnitPoint {
        UnitPoint(x: point.x / AvatarDrawing.side, y: point.y / AvatarDrawing.side)
    }

    // MARK: - Mark

    private struct Mark {
        var symbol: String
        var ink: Color
        var fill: Color
        var middle: CGPoint
    }

    private var markSide: CGFloat { side * 0.36 }

    /// What needs the user stands top right, also on small faces. What the bot is good at only fits a large one.
    private var mark: Mark? {
        let near = markSide * 0.42, far = side - near
        switch mood {
        case .needsYou where size >= 28:
            return Mark(symbol: "hand.raised.fill", ink: .white, fill: ARPalette.rgb(0xC25A00), middle: CGPoint(x: far, y: near))
        case .problem where size >= 28:
            return Mark(symbol: "exclamationmark", ink: .white, fill: ARPalette.rgb(0xC5000F), middle: CGPoint(x: far, y: near))
        default:
            // A symbol typed on a newer system may not exist here.
            guard size >= 64, let symbol = avatar.mark, UIImage(systemName: symbol) != nil else { return nil }
            let isDark = scheme == .dark
            return Mark(
                symbol: symbol, ink: isDark ? .white : color, fill: isDark ? ARPalette.rgb(0x3A3A3D) : .white,
                middle: CGPoint(x: far, y: far))
        }
    }
}

private struct AvatarLayer: Shape {
    let drawing: Path

    func path(in rect: CGRect) -> Path {
        drawing.applying(CGAffineTransform(scaleX: rect.width / AvatarDrawing.side, y: rect.height / AvatarDrawing.side))
    }
}

#Preview("Bodies") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))]) {
            ForEach(BotAvatar.readyMade, id: \.self) { BotAvatarView($0, size: 64) }
        }
    }
}

#Preview("States and sizes") {
    ScrollView([.horizontal, .vertical]) {
        ForEach([20, 28, 52, 96] as [CGFloat], id: \.self) { size in
            HStack {
                ForEach(BotMood.allCases, id: \.self) {
                    BotAvatarView(BotAvatar(.block, .violet, mark: "newspaper"), mood: $0, size: size)
                }
            }
        }
    }
}

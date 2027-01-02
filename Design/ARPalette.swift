import SwiftUI

/// The colors of the app, in one place. The look is monochrome: one tint (the AccentColor asset, black in light mode
/// and white in dark mode), semantic system colors for everything else, and system colors for the Settings tiles.
/// Do not write `Color(red:)`, `Color(hex)` or `UIColor(red:)` in Features (`scripts/source-check.sh` fails on them).
enum ARPalette {
    /// The one tint, read from the AccentColor asset itself. Not `Color.accentColor`: that one resolves from the UIKit tint
    /// of the hosting window, which turns system blue once a chat shows a photo or file card (quickLookPreview), so
    /// pinning it at the root pinned the blue (the reply-parts thread in screenshots 46014514092).
    static let tint = Color("AccentColor")

    /// The bubble of what the user wrote: a light wash of the tint, so body text and a selection stay readable on it.
    static let bubble = tint.opacity(0.12)

    /// Behind the chat of a bot, in the color of its face: enough to tell the chats apart, too little to change how text reads.
    static func wash(_ color: (light: UInt32, dark: UInt32)) -> Color { adaptive(color, light: 0.07, dark: 0.11) }

    /// What the user wrote in the chat of a bot, on `wash`.
    static func bubble(_ color: (light: UInt32, dark: UInt32)) -> Color { adaptive(color, light: 0.15, dark: 0.3) }

    private static func adaptive(_ color: (light: UInt32, dark: UInt32), light: CGFloat, dark: CGFloat) -> Color {
        let inLight = UIColor(rgb(color.light)).withAlphaComponent(light)
        let inDark = UIColor(rgb(color.dark)).withAlphaComponent(dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? inDark : inLight })
    }

    /// Quiet text and symbols that carry meaning, such as a trace row or the chevron that says a row opens. System secondary
    /// is 3.4:1 on white and tertiary 1.7:1; this is 5.7:1 on white and 7.4:1 on black, still clearly below primary.
    static let quiet = Color.primary.opacity(0.6)

    /// A light system color one step darker, so a white symbol on it, or the symbol in it on white, passes 3:1. Mixed in
    /// the system's perceptual space, so the hue stays.
    static func deep(_ color: Color) -> Color { color.mix(with: .black, by: 0.2) }

    /// A fixed color of a drawing of ours, such as a bot's face, written 0xRRGGBB. Never for controls or text.
    static func rgb(_ value: UInt32) -> Color {
        Color(
            .sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

extension EnvironmentValues {
    /// The bubble of what the user wrote. The chat of a bot sets the color of its face.
    @Entry var bubbleFill: Color = ARPalette.bubble
}

extension ContextUse.Part {
    /// The color of the part in the bar and beside its row. The row has the name, so nothing depends on the color.
    var color: Color {
        switch self {
        case .messages: .primary
        case .summary: .gray
        case .files: .blue
        case .tools: .orange
        case .memory: .brown
        case .instructions: .indigo
        }
    }
}

extension SettingsDestination {
    /// The tile color of the row, like iOS Settings: one system color per page, none close to yellow
    /// (a white symbol on yellow fails contrast). The five light ones are a step darker: plain, the white symbol was
    /// 1.8 to 2.3:1 on them, and is now 3.2 to 4.1:1.
    var tileColor: Color {
        switch self {
        case .account: .gray
        case .localModels: ARPalette.deep(.green)
        case .anyRouterModels: .blue
        case .chat: ARPalette.deep(.orange)
        case .responseCustomization: .indigo
        case .presets: ARPalette.deep(.orange)
        case .integrations: .purple
        case .chatBehavior: ARPalette.deep(.teal)
        case .memory: .brown
        case .skills: ARPalette.deep(.mint)
        case .shortcuts: .pink
        case .theme: ARPalette.deep(.cyan)
        case .privacy: .gray
        case .about: .gray
        case .diagnostics: .red
        case .terms: .gray
        case .licenses: .gray
        }
    }
}

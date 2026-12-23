import SwiftUI

/// The colors of the app, in one place. The look is monochrome: one tint (the AccentColor asset, black in light mode
/// and white in dark mode), semantic system colors for everything else, and system colors for the Settings tiles.
/// Do not write `Color(red:)`, `Color(hex)` or `UIColor(red:)` in Features (`scripts/source-check.sh` fails on them).
enum ARPalette {
    /// The one tint, read from the AccentColor asset itself. Not `Color.accentColor`: that one resolves from the UIKit tint
    /// of the hosting window, which turns system blue once a chat shows a photo or file card (quickLookPreview), so
    /// pinning it at the root pinned the blue (the reply-parts thread in screenshots 46014514092).
    static let tint = Color("AccentColor")

    /// A fixed color of a drawing of ours, such as a bot's face, written 0xRRGGBB. Never for controls or text.
    static func rgb(_ value: UInt32) -> Color {
        Color(
            .sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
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
    /// (a white symbol on yellow fails contrast).
    var tileColor: Color {
        switch self {
        case .localModels: .green
        case .anyRouterModels: .blue
        case .responseCustomization: .indigo
        case .presets: .orange
        case .integrations: .purple
        case .chatBehavior: .teal
        case .memory: .brown
        case .skills: .mint
        case .shortcuts: .pink
        case .theme: .cyan
        case .privacy: .gray
        case .about: .gray
        case .diagnostics: .red
        case .terms: .gray
        case .licenses: .gray
        }
    }
}

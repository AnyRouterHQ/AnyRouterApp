import Foundation

/// On-Device Models owns its own sub-pages (Not available, Catalog Sources, Voice): they push from there, not from this list.
/// Chat owns `chatPages` and About owns `aboutPages`: they push from those pages, not from the root. The account row at the
/// top of the root opens `account`.
enum SettingsDestination: Hashable, CaseIterable, Sendable {
    case account
    case localModels, anyRouterModels, chat
    case responseCustomization, presets, integrations, chatBehavior, memory, skills
    case shortcuts, theme, privacy, about
    case diagnostics, terms, licenses

    enum Group: Hashable, CaseIterable, Sendable {
        case models, look, app

        var destinations: [SettingsDestination] {
            switch self {
            case .models: [.localModels, .anyRouterModels, .integrations, .chat]
            case .look: [.theme]
            case .app: [.privacy, .diagnostics, .about]
            }
        }
    }

    static let chatPages: [SettingsDestination] = [.responseCustomization, .presets, .memory, .skills, .chatBehavior, .shortcuts]
    static let aboutPages: [SettingsDestination] = [.terms, .licenses]

    var title: String {
        switch self {
        case .account: "Account"
        case .localModels: "On-Device Models"
        case .anyRouterModels: "AnyRouter Models"
        case .chat: "Chat"
        case .responseCustomization: "Responses"
        case .presets: "Presets"
        case .integrations: "Tools"
        case .chatBehavior: "Chat Behavior"
        case .memory: "Memory"
        case .skills: "Skills"
        case .shortcuts: "Shortcuts & Controls"
        case .theme: "Appearance"
        case .privacy: "Privacy"
        case .about: "About"
        case .diagnostics: "Diagnostics"
        case .terms: "Terms"
        case .licenses: "Licenses"
        }
    }

    var systemImage: String {
        switch self {
        case .account: "person.crop.circle"
        case .localModels: "cube"
        case .anyRouterModels: "cloud"
        case .chat: "bubble.left"
        case .responseCustomization: "slider.horizontal.3"
        case .presets: "text.badge.star"
        case .integrations: "puzzlepiece.extension"
        case .chatBehavior: "bubble.left.and.text.bubble.right"
        case .memory: "brain"
        case .skills: "list.bullet.clipboard"
        case .shortcuts: "square.stack.3d.up"
        case .theme: "circle.lefthalf.filled"
        case .privacy: "lock"
        case .about: "info.circle"
        case .diagnostics: "waveform.path.ecg"
        case .terms: "doc.text"
        case .licenses: "doc.plaintext"
        }
    }

    /// The tile glyph: the page's symbol, except AnyRouter Models, which shows the AnyRouter mark.
    var glyph: SettingsIcon.Glyph {
        self == .anyRouterModels ? .asset(ModelBrand.anyRouterMark) : .symbol(systemImage)
    }

    var group: Group? { Group.allCases.first { $0.destinations.contains(self) } }
}

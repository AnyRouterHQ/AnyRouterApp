import Foundation

/// Where a row of the Apps list leads. `inProgress` means the store already holds the form (a restored run or the
/// composer's draft), so the screen must not reset it.
enum AppsRoute: Hashable, Sendable {
    case decision(String)
    case saved(String)
    case custom
    case extract
    case paper
    case inProgress
}

enum AppEntry: Hashable, Identifiable, Sendable {
    case extract
    case paper
    case customDecision
    case decision(DecisionApp)
    case saved(DecisionApp)

    /// Stable: these become UI test identifiers.
    var id: String {
        switch self {
        case .extract: "extract"
        case .paper: "paper"
        case .customDecision: "custom"
        case .decision(let app): "decision-\(app.id)"
        case .saved(let app): app.id
        }
    }

    var route: AppsRoute {
        switch self {
        case .extract: .extract
        case .paper: .paper
        case .customDecision: .custom
        case .decision(let app): .decision(app.id)
        case .saved(let app): .saved(app.id)
        }
    }
}

import Foundation

/// The one line that stands for a finished tool chain: "Searched the web, read 3 pages, and 2 more steps".
/// Pure and built from localized phrases: each phrase, and each way of joining two or three of them, is its own string,
/// so a translation can reorder the words.
enum ToolSummary {
    static let maxPhrases = 2

    private enum Kind: Hashable {
        case known(ToolLook.Kind)
        case other(String)
    }

    static func text(for steps: [ToolStep]) -> String {
        var groups: [(kind: Kind, count: Int)] = []
        for step in steps {
            let kind = kind(of: step.call.name)
            if let index = groups.firstIndex(where: { $0.kind == kind }) {
                groups[index].count += 1
            } else {
                groups.append((kind, 1))
            }
        }
        var parts = groups.prefix(maxPhrases).map { phrase($0.kind, count: $0.count) }
        let hidden = groups.dropFirst(maxPhrases).reduce(0) { $0 + $1.count }
        if hidden > 0 { parts.append(hidden == 1 ? String(localized: "1 more step") : String(localized: "\(hidden) more steps")) }
        let joined: String
        switch parts.count {
        case 0: return ""
        case 1: joined = parts[0]
        case 2: joined = String(localized: "\(parts[0]) and \(parts[1])")
        default: joined = String(localized: "\(parts[0]), \(parts[1]), and \(parts[2])")
        }
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    private static func kind(of toolName: String) -> Kind {
        if toolName.lowercased().contains("search") { return .known(.search) }
        if let known = ToolLook.named(toolName)?.device?.kind { return .known(known) }
        return .other(toolName)
    }

    private static func phrase(_ kind: Kind, count: Int) -> String {
        switch kind {
        case .known(.search): return String(localized: "searched the web")
        case .known(.page): return count == 1 ? String(localized: "read 1 page") : String(localized: "read \(count) pages")
        case .known(.file): return count == 1 ? String(localized: "read 1 file") : String(localized: "read \(count) files")
        case .known(.calculation): return String(localized: "did the math")
        case .known(.clock): return String(localized: "checked the time")
        case .other(let name): return String(localized: "used \(ToolRowLogic.displayName(for: name))")
        }
    }
}

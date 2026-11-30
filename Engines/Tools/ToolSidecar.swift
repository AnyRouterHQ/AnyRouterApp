import Foundation

/// The layer in front of a small model. A tool is offered only when the question earns it. When several
/// tools match, a decision model may pick one, or none. No answer from that model leaves the word pick.
enum ToolSidecar {
    static let none = "none"

    /// The tools the question earns, at most `max`. Empty when it needs none.
    static func local(_ question: String, from specs: [ToolSpec], max: Int) -> [ToolSpec] {
        ToolPickLogic.pick(question, from: specs, max: max)
    }

    /// What a decision model is asked. `none` is a real option, so a simple question can decline every tool.
    static func decisionQuestion(names: [String]) -> DecisionQuestion {
        DecisionQuestion(
            id: "tool",
            prompt: "Which one tool does this message need? Choose none when it needs no tool.",
            kind: .choice(options: names + [none]))
    }

    /// The decision model's headline, applied to the tools that were already candidates. An unknown headline
    /// leaves the choice to the caller.
    static func apply(headline: String, to specs: [ToolSpec]) -> [ToolSpec]? {
        if headline.compare(none, options: .caseInsensitive) == .orderedSame { return [] }
        let match = specs.filter { $0.name.compare(headline, options: .caseInsensitive) == .orderedSame }
        return match.isEmpty ? nil : match
    }
}

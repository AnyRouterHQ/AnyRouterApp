import Foundation

struct PresetSelection: Equatable, Sendable {
    private var picks: [String: String] = [:]

    func choice(for option: PresetOption) -> PresetOption.Choice {
        if let chosen = option.choices.first(where: { $0.id == picks[option.id] }) { return chosen }
        return option.choices[0]
    }

    mutating func pick(_ choiceID: String, for option: PresetOption) {
        picks[option.id] = choiceID
    }
}

extension PromptPreset {
    var hasOptions: Bool { options?.isEmpty == false }

    var resolvedPrompt: String { PresetOptionsLogic.prompt(self, selection: PresetSelection()) }
}

enum PresetOptionsLogic {
    static func prompt(_ preset: PromptPreset, selection: PresetSelection) -> String {
        guard let options = preset.options else { return preset.prompt }
        return options.reduce(preset.prompt) { text, option in
            text.replacingOccurrences(of: "{\(option.id)}", with: selection.choice(for: option).wording)
        }
    }

    static func composerText(_ preset: PromptPreset, selection: PresetSelection, message: String) -> String {
        var resolved = preset
        resolved.prompt = prompt(preset, selection: selection)
        resolved.options = nil
        return InboundChatLogic.composerText(preset: resolved, text: message)
    }

    static func summary(_ preset: PromptPreset) -> String {
        if let action = preset.action { return action.summary }
        guard let options = preset.options, !options.isEmpty else { return preset.prompt }
        return "Choose " + options.map { $0.title.lowercased() }.joined(separator: " and ")
    }
}

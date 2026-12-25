import Foundation

extension ChatViewModel {
    func suggestions(
        presets: PresetStore, clipboardKind: ClipboardKind?, clipboardContent: ClipboardKind?, isDictating: Bool,
        mentionPanelOpen: Bool
    ) -> ComposerSuggestions? {
        let reply = isStreaming ? nil : messages.last { $0.role == .assistant }
        let state = ComposerSuggestionState(
            chatHasMessages: !messages.isEmpty, inputIsEmpty: input.isEmpty, clipboardKind: clipboardKind,
            clipboardContent: clipboardContent, pasteOffered: pasteOffered,
            // Questions about a reply come when it is done. Reading it earlier would redraw the composer with each word.
            // A card counts as its words: a chip said "Say more about card".
            lastReply: reply?.plainContent ?? "", lastReplyFailed: reply?.failure != nil,
            offersFollowUps: !isStreaming && thread?.agentID == nil,
            isDictating: isDictating, mentionPanelOpen: mentionPanelOpen,
            supportsTools: supportsTools, taskMode: toolsEnabled, supportsVision: model?.supportsVision == true, pastedText: pastedBlock,
            placeholderChoices: placeholderChoices)
        return ComposerSuggestionLogic.visible(state, presets: presets.all, customIDs: presets.customIDs, textPresets: presets.pasteOffered)
    }

    /// A phone use case that only needs the text on the clipboard. `readPhoto`, `askPhoto` and `goOffline` open a picker or a
    /// dialog, so the composer runs them. The clipboard is read here, in the person's own tap.
    @discardableResult
    func run(_ action: PresetAction, skill: String? = nil, clipboardText: () -> String) -> Task<Void, Never>? {
        switch action {
        case .askClipboard:
            if let text = UseCaseLogic.clipboardQuestion(clipboardText()) {
                fill(text)
                inputAuthorship = .mixed
            } else {
                showError("Nothing copied yet.")
            }
            return nil
        case .summarizeLink:
            let request = UseCaseLogic.linkRequest(clipboardText())
            fill(request.text)
            inputAuthorship = .mixed
            armSkill(skill)
            guard request.isReady else { return nil }
            guard supportsTools else {
                showError(UseCaseLogic.cannotOpenLinks(model?.shortName ?? "This model"))
                return nil
            }
            return send()
        case .readPhoto, .goOffline, .askPhoto:
            return nil
        }
    }

    /// A preset chip was tapped. The clipboard row's quick send is handled by the caller; a clipboard tap that gets here fills the field like a starter.
    func choose(_ preset: PromptPreset, mode: ComposerSuggestionMode) {
        switch mode {
        case .starters, .clipboard:
            usePreset(preset)
        case .pasted:
            applyToPaste(preset)
        }
    }
}

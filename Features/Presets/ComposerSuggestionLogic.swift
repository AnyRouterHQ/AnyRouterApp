import Foundation

/// One chip in the row above the composer.
enum ComposerSuggestion: Identifiable, Equatable, Sendable {
    /// What was copied, named by kind ("Clipboard Paste"). Tapping it puts the copy in the composer to edit first.
    case clipboard(ClipboardKind)
    case preset(PromptPreset)
    /// A short question about the reply that just arrived. A tap puts it in the composer.
    case followUp(String)
    /// What the device itself found in a fresh paste (JSON, a token, a cron line, a trace, a color). A tap shows the details.
    case detected(PasteKind)
    /// A menu with every preset and a way to edit them.
    case more

    var id: String {
        switch self {
        case .clipboard: "clipboard"
        case .preset(let preset): "preset.\(preset.id)"
        case .followUp(let text): "follow.\(text)"
        case .detected: "detected"
        case .more: "more"
        }
    }
}

/// What a preset chip does when it is tapped, which depends on why the row is showing.
enum ComposerSuggestionMode: Equatable, Sendable {
    /// An empty chat: the preset prompt goes into the composer.
    case starters
    /// Something was copied elsewhere: a tap on a preset reads it and sends at once.
    case clipboard
    /// A block was just pasted into the composer: the preset is applied to it.
    case pasted
}

/// The row to show, or nothing.
struct ComposerSuggestions: Equatable, Sendable {
    var mode: ComposerSuggestionMode
    var items: [ComposerSuggestion]
    /// A short list of rows on an empty chat; one row of chips once the chat has messages or for a paste.
    var list: Bool
    /// Suggested fills for the blank that is selected in the composer. When there are any, they are the whole row: `items`
    /// is empty and the composer shows `ComposerFillRow` instead of the chips.
    var fills: [String] = []
}

/// Everything that decides whether the row shows.
struct ComposerSuggestionState: Equatable, Sendable {
    var chatHasMessages: Bool
    var inputIsEmpty: Bool
    /// What was copied since the clipboard was last offered, or nil: its chip leads the row (see `ClipboardLauncher`).
    var clipboardKind: ClipboardKind?
    /// What is on the clipboard now, known without reading it, or nil when it is empty or was waved off. It picks the
    /// empty chat's cards.
    var clipboardContent: ClipboardKind?
    /// A block was pasted into the composer and has not been edited since (see `ChatViewModel.pasteOffered`).
    var pasteOffered: Bool
    /// The latest assistant reply, used to suggest a follow-up. Empty when there is none.
    var lastReply: String = ""
    /// The latest reply ended with an error, so there is nothing to ask about it.
    var lastReplyFailed = false
    /// A finished reply of a plain chat. While one is being written there is nothing to ask about yet, and a bot asks itself.
    var offersFollowUps = true
    var isDictating: Bool
    /// The @ list is open.
    var mentionPanelOpen: Bool
    /// The model can call tools (the clock, the page reader).
    var supportsTools: Bool
    /// The Task switch is on (`ChatViewModel.toolsEnabled`): the empty chat offers tasks instead of the chat starters.
    var taskMode: Bool
    /// The model can see photos.
    var supportsVision: Bool
    /// The block that was pasted, read by `PasteLogic.detect`. Only used while `pasteOffered`.
    var pastedText: String
    /// The fills for the blank a preset left selected in the composer (see `ComposerPlaceholderChoices`). Empty when none is selected.
    var placeholderChoices: [String]
}

/// The one place that decides what appears above the composer. No UI, so it is tested directly.
/// Short questions offered above the composer once a reply exists. They replace the fixed preset chips.
enum FollowUpLogic {
    static func questions(after reply: String) -> [String] {
        let topic = topic(in: reply)
        if topic.isEmpty {
            return ["Say that more simply", "Give me an example", "What should I do next?"]
        }
        return ["Say more about \(topic)", "Give me an example", "What should I do next?"]
    }

    /// The first few words of the reply, so the chip names what it follows without quoting the whole answer. `reply` has
    /// its cards in words (`MessageRecord.plainContent`). Empty when the reply starts with something that is not the name
    /// of a topic: code, a question or a web address.
    static func topic(in reply: String) -> String {
        guard let first = reply.split(whereSeparator: \.isNewline).first(where: { !$0.allSatisfy(\.isWhitespace) }),
              !first.contains("```"), !first.contains("~~~"), !first.contains("|") else { return "" }
        let line = ThreadRowLogic.plainLine(String(first)).replacingOccurrences(of: #"^\d+[.)] "#, with: "", options: .regularExpression)
        let end = line.range(of: #"[.?:](?=\s|$)"#, options: .regularExpression)
        if line.contains("://") || end.map({ line[$0] == "?" }) == true { return "" }
        var topic = ""
        for word in line[..<(end?.lowerBound ?? line.endIndex)].split(whereSeparator: \.isWhitespace).prefix(6) {
            let longer = topic.isEmpty ? String(word) : "\(topic) \(word)"
            if longer.count > 42 { break }
            topic = longer
        }
        return topic
    }
}

enum ComposerSuggestionLogic {
    /// Preset chips in the row for a copy or a paste. The rest are in the More menu.
    static let maxPresets = 4
    /// Rows in the empty chat's list: the person's own presets, then `starterPresetIDs`, or the copy's actions. Three
    /// keep the list short over the composer; More holds the rest.
    static let maxStarters = 3

    /// Rules, first match wins:
    /// - nothing while dictating or while the @ list is open;
    /// - a blank of a preset is selected and has fills: just those fills;
    /// - a fresh paste in the composer: what the device found in it (JSON, a token ...), if anything, then the text presets, to
    ///   apply to that text. Nothing reads the clipboard: only text already in the composer is looked at;
    /// - nothing while the composer has text;
    /// - a chat with messages: the waiting copy's chip, then questions about the last reply, unless it failed, is still being
    ///   written or is a bot's;
    /// - an empty chat: a list of what to do with the clipboard (`clipboardPresetIDs`), or the person's own presets and
    ///   the general starters (`starterPresetIDs`, or the presets marked `task` in Task mode on a model with tools) when nothing useful is there. No copy chip: the first row already
    ///   says what it does with the copy, and the list keeps to rows and More.
    ///
    /// `presets` are the visible ones (the person's first, `customIDs`), `textPresets` the ones offered on a paste.
    static func visible(
        _ state: ComposerSuggestionState, presets: [PromptPreset], customIDs: Set<String>, textPresets: [PromptPreset]
    ) -> ComposerSuggestions? {
        guard !state.isDictating, !state.mentionPanelOpen else { return nil }
        if !state.placeholderChoices.isEmpty {
            return ComposerSuggestions(mode: .starters, items: [], list: false, fills: state.placeholderChoices)
        }
        if state.pasteOffered, !state.inputIsEmpty {
            return row(.pasted, list: false, leading: detected(in: state.pastedText), presets: textPresets)
        }
        guard state.inputIsEmpty else { return nil }
        if state.chatHasMessages {
            let followUps = state.lastReplyFailed || !state.offersFollowUps ? [] : FollowUpLogic.questions(after: state.lastReply).map { ComposerSuggestion.followUp($0) }
            let leading = state.clipboardKind.map { [ComposerSuggestion.clipboard($0)] } ?? []
            let items = leading + followUps
            return items.isEmpty ? nil : ComposerSuggestions(mode: .starters, items: items, list: false)
        }
        let onClipboard = (state.clipboardContent ?? state.clipboardKind).map { quickActions($0, state) } ?? []
        if !onClipboard.isEmpty {
            return row(.clipboard, list: true, leading: [], presets: pick(onClipboard, from: presets), limit: maxStarters)
        }
        // Task starters need tools, so a model without them keeps the chat starters whatever the switch says.
        let general = state.taskMode && state.supportsTools
            ? presets.filter { $0.task && !customIDs.contains($0.id) } : pick(starterPresetIDs, from: presets)
        // A custom preset may reuse a bundled id; the first one (the person's) wins.
        var seen = Set<String>()
        let starters = (presets.filter { customIDs.contains($0.id) } + general).filter { seen.insert($0.id).inserted }
        return row(.starters, list: true, leading: [], presets: starters, limit: maxStarters)
    }

    /// The quick actions for what was copied, by preset id, in order. A link needs tools to open the page, a picture a
    /// model that sees it; reading the text in a picture runs on the device. Empty when nothing fits.
    static func clipboardPresetIDs(_ kind: ClipboardKind, tools: Bool, vision: Bool) -> [String] {
        switch kind {
        case .text: ["fix-english", "explain-text", "translate", "summarize", "reply-to-this"]
        case .link: tools ? ["summarize-link", "about-link"] : []
        case .image: vision ? ["describe-image", "read-photo"] : ["read-photo"]
        }
    }

    /// The empty chat's starters when the clipboard has nothing to act on, in this order (operator's set first). A tap
    /// puts the prompt in the field to edit; it never sends.
    static let starterPresetIDs = [
        "surprise-me", "write-professionally", "spanish-week", "plan-day", "explain-simply", "summarize", "brainstorm",
    ]

    /// Whether a tap on this preset acts on the copy. A pick from More that is not one of the copy's actions (a plan, a
    /// phone use case) runs as usual and never reads the clipboard.
    static func actsOnClipboard(_ preset: PromptPreset, kind: ClipboardKind, tools: Bool, vision: Bool) -> Bool {
        clipboardPresetIDs(kind, tools: tools, vision: vision).contains(preset.id)
    }

    // MARK: Paste details

    /// The chip for a paste the device recognizes. Plain text gets none: a model reads it.
    static func detected(in pasted: String) -> [ComposerSuggestion] {
        let kind = PasteLogic.detect(pasted)
        return kind == .text ? [] : [.detected(kind)]
    }

    /// The SF Symbol of a detected kind's chip.
    static func symbol(_ kind: PasteKind) -> String {
        switch kind {
        case .json: "curlybraces"
        case .jwt: "key"
        case .cron: "clock"
        case .stackTrace: "ladybug"
        case .color: "paintpalette"
        case .text: "doc.text"
        }
    }

    // MARK: Prefill

    /// The first blank to fill in a prompt, such as "[a topic]": square brackets around a short line that is not a
    /// markdown link. The composer puts the cursor on it.
    static func placeholderRange(in text: String) -> Range<String.Index>? {
        var searchStart = text.startIndex
        while let open = text[searchStart...].firstIndex(of: "[") {
            guard let close = text[open...].firstIndex(of: "]") else { return nil }
            let inner = text[text.index(after: open)..<close]
            // "[a [b] c]": the blank is the innermost one.
            if let nested = inner.lastIndex(of: "[") {
                searchStart = nested
                continue
            }
            let afterClose = text.index(after: close)
            let isLink = afterClose < text.endIndex && text[afterClose] == "("
            if !inner.isEmpty, inner.count <= 60, !inner.contains("\n"), !isLink {
                return open..<afterClose
            }
            searchStart = afterClose
        }
        return nil
    }

    /// What a preset puts in the field. An empty field gets the prompt. Text already there is kept: it fills the
    /// prompt's first blank, or follows the prompt.
    static func prefill(_ prompt: String, into input: String) -> String {
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return prompt }
        if let blank = placeholderRange(in: prompt) { return prompt.replacingCharacters(in: blank, with: typed) }
        return prompt.hasSuffix("\n") ? prompt + typed : prompt + "\n\n" + typed
    }

    private static func quickActions(_ kind: ClipboardKind, _ state: ComposerSuggestionState) -> [String] {
        clipboardPresetIDs(kind, tools: state.supportsTools, vision: state.supportsVision)
    }

    /// The presets with these ids, in this order. A hidden preset is simply left out.
    private static func pick(_ ids: [String], from presets: [PromptPreset]) -> [PromptPreset] {
        ids.compactMap { id in presets.first { $0.id == id } }
    }

    private static func row(
        _ mode: ComposerSuggestionMode, list: Bool, leading: [ComposerSuggestion], presets: [PromptPreset], limit: Int = maxPresets
    ) -> ComposerSuggestions? {
        let shown = presets.prefix(limit).map(ComposerSuggestion.preset)
        // More is there whenever a preset is: it lists every preset, not just the ones that did not fit.
        let items = leading + shown + (shown.isEmpty ? [] : [.more])
        return items.isEmpty ? nil : ComposerSuggestions(mode: mode, items: items, list: list)
    }
}

import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

@MainActor
struct ComposerSuggestionTests {
    private func preset(_ id: String, offered: Bool = false, options: Bool = false) -> PromptPreset {
        var made = PromptPreset(
            id: id, title: id.capitalized, prompt: "\(id):\n", category: .write, symbol: "sparkles",
            options: options ? [PresetOption(id: "tone", title: "Tone", choices: [.init(id: "plain", title: "Plain", wording: "plain")])] : nil,
            offerOnPaste: offered)
        made.task = taskRow.contains("preset.\(id)")
        return made
    }

    private let six = ["a", "b", "c", "d", "e", "f"]

    private let catalog = [
        "fix-english", "explain-text", "translate", "summarize", "reply-to-this", "summarize-link", "about-link", "describe-image",
        "read-photo", "what-time", "plan-day", "write-message", "ask-photo", "explain-simply", "what-can-you-do",
        "write-professionally", "surprise-me", "spanish-week", "brainstorm", "research-web", "compare-products", "plan-trip",
    ]

    private let taskRow = ["preset.research-web", "preset.compare-products", "preset.plan-trip"]

    private let starterRow = ["preset.surprise-me", "preset.write-professionally", "preset.spanish-week"]

    private func state(
        messages: Bool = false, empty: Bool = true, clipboard: ClipboardKind? = nil, content: ClipboardKind? = nil,
        pasted: Bool = false, dictating: Bool = false, mentions: Bool = false, tools: Bool = true, task: Bool = false, vision: Bool = true,
        pastedText: String = "", fills: [String] = []
    ) -> ComposerSuggestionState {
        ComposerSuggestionState(chatHasMessages: messages, inputIsEmpty: empty, clipboardKind: clipboard, clipboardContent: content,
                                pasteOffered: pasted, isDictating: dictating, mentionPanelOpen: mentions,
                                supportsTools: tools, taskMode: task, supportsVision: vision, pastedText: pastedText, placeholderChoices: fills)
    }

    private func show(
        _ state: ComposerSuggestionState, presets: [String]? = nil, custom: Set<String> = [], text: [String] = ["fix", "sum"]
    ) -> ComposerSuggestions? {
        ComposerSuggestionLogic.visible(
            state, presets: (presets ?? catalog).map { preset($0) }, customIDs: custom, textPresets: text.map { preset($0) })
    }

    private func ids(_ suggestions: ComposerSuggestions?) -> [String] { suggestions?.items.map(\.id) ?? [] }

    @Test func aSelectedBlankShowsOnlyItsFills() {
        let fills = ["one", "two", "three"]
        for current in [state(empty: false, fills: fills), state(messages: true, empty: false, pasted: true, fills: fills)] {
            let shown = show(current)
            #expect(shown?.fills == fills && shown?.items.isEmpty == true && shown?.list == false)
        }
        #expect(show(state(empty: false, dictating: true, fills: fills)) == nil, "dictation wins")
        #expect(show(state(empty: false, mentions: true, fills: fills)) == nil, "the @ list wins")
        #expect(show(state(empty: false))?.fills.isEmpty != false, "no blank, no fills")
    }

    @Test func nothingCopiedOffersTheStartersInOrder() {
        let shown = show(state())
        #expect(shown?.mode == .starters && shown?.list == true)
        #expect(ids(shown) == starterRow + ["more"])
        #expect(Array(ComposerSuggestionLogic.starterPresetIDs.prefix(4)) == ["surprise-me", "write-professionally", "spanish-week", "plan-day"])
    }

    @Test func everyModelGetsTheSameStarters() {
        #expect(ids(show(state(tools: false, vision: false))) == starterRow + ["more"])
    }

    @Test func taskModeOffersTheTaskStartersAndChatModeTheOthers() {
        #expect(ids(show(state(task: true))) == taskRow + ["more"])
        #expect(ids(show(state(task: false))) == starterRow + ["more"])
        #expect(show(state(task: true))?.mode == .starters)
    }

    @Test func taskModeOnAModelWithoutToolsKeepsTheChatStarters() {
        #expect(ids(show(state(tools: false, task: true))) == starterRow + ["more"])
    }

    @Test func yourOwnPresetsLeadTheTaskStartersToo() {
        let shown = show(state(task: true), presets: ["mine"] + catalog, custom: ["mine"])
        #expect(ids(shown) == ["preset.mine"] + taskRow.prefix(2) + ["more"])
        let both = show(state(task: true), presets: ["research-web"] + catalog, custom: ["research-web"])
        #expect(ids(both) == taskRow + ["more"], "a custom task preset is not listed twice")
    }

    @Test func theClipboardActionsWinOverTheTaskStarters() {
        #expect(show(state(content: .text, task: true))?.mode == .clipboard)
    }

    @Test func yourOwnPresetsLeadTheStartersUpToThreeRows() {
        let shown = show(state(), presets: ["mine"] + catalog, custom: ["mine"])
        #expect(ids(shown) == ["preset.mine"] + starterRow.prefix(2) + ["more"])
        let many = (1...9).map { "mine\($0)" }
        let crowded = show(state(), presets: many + catalog, custom: Set(many))
        #expect(ids(crowded) == many.prefix(ComposerSuggestionLogic.maxStarters).map { "preset.\($0)" } + ["more"])
    }

    @Test func copiedTextTurnsTheListIntoActionsOnItAndMoreHoldsTheRest() {
        let shown = show(state(content: .text))
        #expect(shown?.mode == .clipboard && shown?.list == true)
        #expect(ids(shown) == ["preset.fix-english", "preset.explain-text", "preset.translate", "more"])
    }

    @Test func aFreshCopyOnAnEmptyChatIsOnlyCards() {
        let shown = show(state(clipboard: .text, content: .text))
        #expect(ids(shown) == ["preset.fix-english", "preset.explain-text", "preset.translate", "more"])
        #expect(ids(show(state(clipboard: .image))) == ["preset.describe-image", "preset.read-photo", "more"],
                "the offer alone picks the cards too")
    }

    /// Opening a page needs tools; without them a link has nothing to act on, so the general starters show.
    @Test func aLinkIsOfferedOnlyToAModelThatCanOpenIt() {
        #expect(ids(show(state(content: .link))) == ["preset.summarize-link", "preset.about-link", "more"])
        let noTools = show(state(clipboard: .link, content: .link, tools: false))
        #expect(noTools?.mode == .starters)
        #expect(ids(noTools) == starterRow + ["more"])
    }

    @Test func aPictureIsDescribedOnlyByAModelThatSeesIt() {
        #expect(ids(show(state(content: .image))) == ["preset.describe-image", "preset.read-photo", "more"])
        #expect(ids(show(state(content: .image, vision: false))) == ["preset.read-photo", "more"])
    }

    /// More lists every preset; only the copy's own actions read it, so "Answer offline" from More never sends the copy.
    @Test func onlyTheCopysOwnActionsReadIt() {
        #expect(ComposerSuggestionLogic.actsOnClipboard(preset("summarize"), kind: .text, tools: false, vision: false))
        #expect(!ComposerSuggestionLogic.actsOnClipboard(preset("go-offline"), kind: .text, tools: true, vision: true))
        #expect(!ComposerSuggestionLogic.actsOnClipboard(preset("summarize-link"), kind: .link, tools: false, vision: true))
        #expect(ComposerSuggestionLogic.actsOnClipboard(preset("summarize-link"), kind: .link, tools: true, vision: false))
    }

    @Test func aHiddenPresetIsLeftOut() {
        let shown = show(state(content: .text), presets: catalog.filter { $0 != "explain-text" })
        #expect(ids(shown) == ["preset.fix-english", "preset.translate", "preset.summarize", "more"])
    }

    private let json = #"{"name": "Ada", "tags": ["math", "code"]}"#

    @Test func aPastedJSONLeadsTheRow() {
        let shown = show(state(empty: false, pasted: true, pastedText: json))
        #expect(ids(shown) == ["detected", "preset.fix", "preset.sum", "more"])
        #expect(shown?.mode == .pasted && shown?.list == false)
        #expect(shown?.items.first == .detected(PasteLogic.detect(json)))
        #expect(ids(show(state(empty: false, pasted: true, pastedText: "#FF8800"), text: [])) == ["detected"], "a chip alone is still a row")
    }

    @Test func plainTextAndTypedTextGetNoDetectedChip() {
        #expect(ids(show(state(empty: false, pasted: true, pastedText: "Fix the mistakes in this sentence, please."))) == ["preset.fix", "preset.sum", "more"])
        #expect(ids(show(state(empty: false, pasted: true))) == ["preset.fix", "preset.sum", "more"])
        #expect(show(state(empty: false, pasted: false, pastedText: json)) == nil, "typing is not a paste")
    }

    @Test func everyKindHasItsOwnRealSymbol() {
        let kinds: [PasteKind] = [
            .json(pretty: ""), .jwt(header: "", payload: "", expiry: nil), .cron(fields: [], summary: ""),
            .stackTrace(language: "Swift", frames: []), .color(hex: "", rgb: ""), .text,
        ]
        let symbols = kinds.map { ComposerSuggestionLogic.symbol($0) }
        #expect(Set(symbols).count == kinds.count)
        for symbol in symbols { #expect(UIImage(systemName: symbol) != nil, "\(symbol)") }
    }

    @Test func aFollowUpNamesTheReply() {
        #expect(FollowUpLogic.questions(after: "Actors isolate their state. They do not share it.") == [
            "Say more about Actors isolate their state", "Give me an example", "What should I do next?",
        ])
    }

    @Test func aFollowUpDropsTheReplyMarkdown() {
        #expect(FollowUpLogic.topic(in: "An **actor** protects its own mutable state. More.") == "An actor protects its own mutable")
        #expect(FollowUpLogic.topic(in: "## Use `await` with [actors](https://example.com) here") == "Use await with actors here")
    }

    /// Six long words would make a chip wider than the phone, so the topic stops at 42 characters.
    @Test func aLongReplyIsCutBeforeTheChipGetsTooWide() {
        let reply = "1234567890 1234567890 1234567890 12345678 MORE than the chip can show."
        #expect(FollowUpLogic.topic(in: reply) == "1234567890 1234567890 1234567890 12345678")
        #expect(FollowUpLogic.questions(after: reply).first == "Say more about 1234567890 1234567890 1234567890 12345678")
    }

    /// TestFlight #108: "Say that more simply" stood over a bot that was still working.
    @Test func noQuestionsWhileAReplyIsWrittenOrInABotsChatAndTheCopyKeepsItsChip() {
        var running = state(messages: true)
        running.offersFollowUps = false
        #expect(show(running) == nil)
        var copied = state(messages: true, clipboard: .text)
        copied.offersFollowUps = false
        #expect(show(copied)?.items == [.clipboard(.text)])
    }

    /// A chip said "Say more about card" after a reply that was only a card.
    @Test func aFollowUpNeverNamesACardsFenceCodeOrAQuestion() {
        func card(_ json: String) -> String {
            MessageRecord(role: .assistant, content: "```card\n\(json)\n```").plainContent
        }
        #expect(FollowUpLogic.topic(in: card(#"{"kind":"timeline","title":"Four days in Lisbon","entries":[{"title":"Sintra"}]}"#))
            == "Four days in Lisbon")
        #expect(FollowUpLogic.topic(in: card(#"{"kind":"choice","question":"Which train?","options":["Early","Late"]}"#)).isEmpty,
                "a question is not a topic")
        for reply in ["", " \n", "```swift\nlet a = 1\n```", "~~~\na\n~~~", "| A | B |\n|---|---|", "https://example.com/a"] {
            #expect(FollowUpLogic.questions(after: reply).first == "Say that more simply", "\(reply)")
        }
        #expect(FollowUpLogic.topic(in: "\n  \n1. Pack light: one bag") == "Pack light")
        #expect(FollowUpLogic.topic(in: "Swift 6.2 is out. Try it.") == "Swift 6.2 is out")
        #expect(FollowUpLogic.topic(in: String(repeating: "x", count: 43)).isEmpty, "a word is never cut in the middle")
    }

    @Test func aReplyThatFailedGetsNoQuestionsAboutIt() async throws {
        var failed = state(messages: true)
        failed.lastReplyFailed = true
        #expect(show(failed) == nil)
        failed.clipboardKind = .text
        #expect(ids(show(failed)) == ["clipboard"], "the copy is still offered")
        let vm = try await chat(ScriptedEngine(failure: "no network"))
        vm.input = "hello"
        await vm.send()?.value
        #expect(vm.messages.last?.failure != nil)
        #expect(suggestions(vm, store()) == nil)
    }

    @Test func theFollowUpsReadACardAsItsWords() async throws {
        let vm = try await chat(ScriptedEngine(chunks: ["```card\n" + #"{"kind":"draft","title":"Message for Alex","text":"See you at nine."}"# + "\n```"]))
        vm.input = "Write to Alex"
        await vm.send()?.value
        #expect(ids(suggestions(vm, store())).first == "follow.Say more about See you at nine")
    }

    @Test func aChatWithMessagesOffersFollowUpsInsteadOfPresets() {
        let idle = show(state(messages: true))
        #expect(idle?.list == false)
        #expect(ids(idle) == FollowUpLogic.questions(after: "").map { "follow.\($0)" })
        let sitting = show(state(messages: true, content: .text))
        let onlyFollowUps = sitting?.items.allSatisfy { item in
            if case .followUp = item { return true }
            return false
        } ?? false
        #expect(onlyFollowUps)
        let row = ids(show(state(messages: true, clipboard: .text, content: .text)))
        #expect(row.first == "clipboard")
        #expect(!row.contains("preset.fix-english"))
        #expect(row.contains { $0.hasPrefix("follow.") })
    }

    @Test func typingHidesEverythingAndAPasteIsTheOnlyTextThatKeepsItShowing() {
        #expect(show(state(empty: false)) == nil)
        #expect(show(state(empty: false, clipboard: .text, content: .text)) == nil, "the clipboard is offered to an empty composer only")
        let pasted = show(state(empty: false, pasted: true))
        #expect(pasted?.mode == .pasted && pasted?.list == false)
    }

    @Test func dictatingAndTheAtListHideEveryMode() {
        for flags in [state(dictating: true), state(mentions: true),
                      state(clipboard: .text, dictating: true), state(content: .text, mentions: true),
                      state(empty: false, pasted: true, dictating: true), state(empty: false, pasted: true, mentions: true)] {
            #expect(show(flags) == nil)
        }
    }

    @Test func aFreshPasteShowsTextPresetsWithoutAPasteButton() {
        #expect(ids(show(state(empty: false, pasted: true))) == ["preset.fix", "preset.sum", "more"])
        #expect(show(state(empty: false, clipboard: .text, pasted: true))?.mode == .pasted, "a paste wins over the clipboard offer")
        #expect(ids(show(state(empty: false, pasted: true), text: six)) == ["preset.a", "preset.b", "preset.c", "preset.d", "more"])
    }

    @Test func noPresetsMeansNoMoreMenuAndNoEmptyRow() {
        #expect(ids(show(state(messages: true, clipboard: .text), presets: [])).first == "clipboard")
        #expect(show(state(clipboard: .text), presets: []) == nil)
        #expect(show(state(), presets: []) == nil)
        #expect(show(state(empty: false, pasted: true), text: []) == nil)
    }

    private func chat(_ engine: ScriptedEngine = ScriptedEngine(chunks: ["ok"])) async throws -> ChatViewModel {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        return ChatViewModel(thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models)
    }

    private func store() -> PresetStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("suggestions-\(UUID().uuidString).json")
        return PresetStore(fileURL: url, builtIns: [preset("fix", offered: true), preset("reply", offered: true, options: true)]
            + catalog.map { preset($0) })
    }

    private func suggestions(_ vm: ChatViewModel, _ presets: PresetStore, clipboard: ClipboardKind? = nil) -> ComposerSuggestions? {
        vm.suggestions(presets: presets, clipboardKind: clipboard, clipboardContent: clipboard, isDictating: false, mentionPanelOpen: false)
    }

    @Test func aNewChatShowsStartersForItsModelAndTheyGoAfterTheFirstMessage() async throws {
        let vm = try await chat()
        let presets = store()
        let first = suggestions(vm, presets)
        #expect(first?.mode == .starters)
        #expect(first?.items.dropLast().map(\.id) == starterRow)
        presets.add(title: "Mine", prompt: "Mine", category: .write)
        #expect(suggestions(vm, presets)?.items.first?.id == "preset.\(presets.custom[0].id)", "your own preset leads")
        vm.input = "hello"
        await vm.send()?.value
        let after = suggestions(vm, presets)
        #expect(after?.list == false)
        #expect(ids(after) == FollowUpLogic.questions(after: "ok").map { "follow.\($0)" })
    }

    @Test func theSwitchSwapsTheStartersOfTheChat() async throws {
        let vm = try await chat()
        let presets = store()
        vm.setToolsEnabled(false)
        #expect(suggestions(vm, presets)?.items.dropLast().map(\.id) == starterRow)
        vm.setToolsEnabled(true)
        #expect(suggestions(vm, presets)?.items.dropLast().map(\.id) == (vm.supportsTools ? taskRow : starterRow))
    }

    @Test func typingHidesTheRowAndAPasteBringsTheTextPresetsBack() async throws {
        let vm = try await chat()
        let presets = store()
        vm.input = "hi"
        vm.inputChanged(from: "", to: "hi")
        #expect(suggestions(vm, presets) == nil)
        let pasted = "hi This sentence has a few mistakes in it, please fix them."
        vm.input = pasted
        vm.inputChanged(from: "hi", to: pasted)
        let shown = suggestions(vm, presets)
        #expect(shown?.mode == .pasted)
        #expect(ids(shown) == ["preset.fix", "preset.reply", "more"])
    }

    @Test func aStarterTapFillsTheComposer() async throws {
        let vm = try await chat()
        vm.choose(preset("plan"), mode: .starters)
        #expect(vm.input == "plan:\n")
        #expect(vm.placeholder == nil, "no blank, so the cursor goes to the end")
    }

    @Test func aStarterTapPrefillsTheFieldAtItsFirstBlankAndSendsNothing() async throws {
        let vm = try await chat()
        var plan = preset("plan-day")
        plan.prompt = "Plan my day. Here is what I need to do: [your tasks]. Start at [8:00]."
        vm.choose(plan, mode: .starters)
        #expect(vm.input == plan.prompt)
        let blank = try #require(vm.placeholder)
        #expect(vm.input[blank] == "[your tasks]")
        #expect(vm.messages.isEmpty, "nothing was sent")
    }

    @Test func theFirstBlankIsAShortBracketedPhraseNotALink() {
        func blank(_ text: String) -> String? { ComposerSuggestionLogic.placeholderRange(in: text).map { String(text[$0]) } }
        #expect(blank("Explain [a topic] simply, see [b].") == "[a topic]")
        #expect(blank("See [the docs](https://example.com) and fill [this].") == "[this]")
        #expect(blank("Nothing to fill.") == nil)
        #expect(blank("Empty [] then [real one]") == "[real one]")
        #expect(blank("An open [bracket only") == nil)
        #expect(blank("Line [one\ntwo] then [ok]") == "[ok]")
        #expect(blank("[" + String(repeating: "x", count: 61) + "] then [short]") == "[short]")
        #expect(blank("Nested [a [b] c]") == "[b]")
    }

    @Test func aPresetKeepsWhatIsAlreadyTyped() {
        #expect(ComposerSuggestionLogic.prefill("Explain [a topic] simply.", into: "  ") == "Explain [a topic] simply.")
        #expect(ComposerSuggestionLogic.prefill("Explain [a topic] simply.", into: " tides ") == "Explain tides simply.")
        #expect(ComposerSuggestionLogic.prefill("Summarize this.\n\nText:\n", into: "Notes") == "Summarize this.\n\nText:\nNotes")
        #expect(ComposerSuggestionLogic.prefill("Surprise me.", into: "space") == "Surprise me.\n\nspace")
    }

    @Test func aTapAfterAPasteWrapsThePastedText() async throws {
        let vm = try await chat()
        let paragraph = "This sentence has a few mistakes in it, please fix them."
        vm.input = paragraph
        vm.inputChanged(from: "", to: paragraph)
        vm.choose(preset("fix", offered: true), mode: .pasted)
        #expect(vm.input == "fix:\n" + paragraph)
        #expect(!vm.pasteOffered)
    }

    @Test func aPresetWithPickersOpensItsChoicesInEveryMode() async throws {
        for mode in [ComposerSuggestionMode.starters, .clipboard, .pasted] {
            let vm = try await chat()
            vm.input = "A long enough message to reply to, honestly."
            vm.choose(preset("reply", offered: true, options: true), mode: mode)
            #expect(vm.presetNeedingChoices?.id == "reply")
        }
    }
}

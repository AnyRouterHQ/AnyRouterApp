import Foundation
import Testing
@testable import AnyRouter

private let dark = AppSettingOption(value: "dark", title: "Dark")
private let light = AppSettingOption(value: "light", title: "Light")
private let local = AppSettingOption(value: "gguf/small", title: "Small")
private let paid = AppSettingOption(value: "anyrouter/paid", title: "Paid", place: .anyRouter, inputPrice: "$1", outputPrice: "$3")
private let bot = AppSettingOption(value: "b1", title: "News")

private func record(
    _ setting: AppSetting = .theme, bot: AppSettingOption? = nil, old: AppSettingOption? = light, new: AppSettingOption = dark,
    _ state: AppChangeRecord.State = .done
) -> AppChangeRecord {
    AppChangeRecord(setting: setting, bot: bot, old: old, new: new, state: state)
}

struct AppChangeLogicTests {
    @Test func aCardForACloudModelNamesThePriceAndWhoGetsTheMessages() {
        let card = AppChangeLogic.card(for: AppChange(setting: .chatModel, old: local, new: paid))
        #expect(card.title == "Use another model in this chat?")
        #expect(card.rows.map(\.line) == ["Small → Paid", "$1 and $3"])
        #expect(card.rows.map(\.spoken) == ["Model, now Small, then Paid", "Price in and out, $1 and $3"])
        #expect(card.rows.map(\.id) == ["Model", "Price in and out"])
        #expect(card.notes == [
            "Prices are for one million tokens. It uses your credit.",
            "The messages of this chat go to AnyRouter and to the company that runs the model.",
            "Only this chat changes, not your default model.",
        ])
        #expect(card.yes == "Change" && card.no == "Not Now")
        #expect(card.text.hasPrefix("Model: Small → Paid\nPrice in and out: $1 and $3\nPrices are"))
    }

    @Test func aCardSaysWhatItDoesNotKnowAndWhatIsFree() {
        var unknown = paid
        (unknown.inputPrice, unknown.outputPrice) = (nil, nil)
        let blank = AppChangeLogic.card(for: AppChange(setting: .chatModel, old: paid, new: unknown))
        #expect(blank.rows.count == 1 && blank.notes.first == "The price is not known.")
        var free = paid
        (free.inputPrice, free.outputPrice) = ("Free", "Free")
        let none = AppChangeLogic.card(for: AppChange(setting: .chatModel, old: paid, new: free))
        #expect(none.rows.last?.line == "$1 and $3 → Free")
        #expect(!none.notes.contains { $0.contains("credit") })
        let apple = AppChangeLogic.card(for: AppChange(
            setting: .chatModel, old: local, new: AppSettingOption(value: "apple/cloud", title: "Apple", place: .apple)))
        #expect(apple.notes.first == "The messages of this chat go to Apple’s servers.")
        let device = AppChangeLogic.card(for: AppChange(setting: .chatModel, old: paid, new: local))
        #expect(device.notes == ["Only this chat changes, not your default model."])
    }

    @Test func moreAccessHasTheWordsOfAPermission() {
        let on = AppChangeLogic.card(for: AppChange(setting: .chatTools, old: AppSettingLogic.chat, new: AppSettingLogic.task))
        #expect(on.title == "Turn on tools in this chat?" && on.yes == "Allow" && on.no == "Don’t Allow")
        #expect(on.rows.map(\.line) == ["Chat → Task"] && on.rows.map(\.label) == ["Mode"] && on.notes.count == 1)
        let off = AppChangeLogic.card(for: AppChange(setting: .chatTools, old: AppSettingLogic.task, new: AppSettingLogic.chat, isMixed: true))
        #expect(off.title == "Turn off tools in this chat?" && off.notes == [AppChangeLogic.mixedNote])
    }

    @Test func theOtherCardsSayWhatHappens() {
        let compact = AppChangeLogic.card(for: AppChange(setting: .compactChat, new: AppSettingLogic.now, isMixed: true))
        #expect(compact.title == "Compact this conversation?" && compact.rows.isEmpty && compact.notes.count == 2)
        let pause = AppChangeLogic.card(for: AppChange(
            setting: .pauseBot, bot: bot, old: AppSettingLogic.active, new: AppSettingLogic.paused, isMixed: true))
        #expect(pause.title == "Pause “News”?" && pause.rows.map(\.label) == ["Status"] && pause.notes.count == 2)
        let theme = AppChangeLogic.card(for: AppChange(setting: .theme, old: light, new: dark, isMixed: true))
        #expect(theme.title == "Change this setting?" && theme.rows.map(\.line) == ["Light → Dark"] && theme.notes == [AppChangeLogic.mixedNote])
    }

    @Test func undoIsOfferedOnlyWhileTheValueIsStillTheOneThatWasSet() {
        #expect(AppChangeLogic.canUndo(record(), current: dark))
        #expect(!AppChangeLogic.canUndo(record(), current: light), "changed since, by hand")
        #expect(!AppChangeLogic.canUndo(record(), current: nil), "gone")
        #expect(!AppChangeLogic.canUndo(record(.theme, .undone), current: dark))
        #expect(!AppChangeLogic.canUndo(record(.theme, .declined), current: dark))
        let action = record(.compactChat, old: nil, new: AppSettingLogic.now)
        #expect(!AppChangeLogic.canUndo(action, current: nil))
        #expect(AppChangeLogic.state(of: action, current: nil) == .done)
    }

    @Test func aCardThatIsOverSaysWhatHappened() {
        #expect(AppChangeLogic.title(of: record()) == "Theme")
        #expect(AppChangeLogic.title(of: record(.pauseBot, bot: bot)) == "News")
        #expect(AppChangeLogic.detail(of: record(), .done) == "Was Light, now Dark")
        #expect(AppChangeLogic.detail(of: record(), .undone) == "Back to Light")
        #expect(AppChangeLogic.detail(of: record(), .declined) == "Not changed")
        #expect(AppChangeLogic.detail(of: record(), .changedSince).hasPrefix("Was changed again"))
        let action = record(.compactChat, old: nil, new: AppSettingLogic.now)
        #expect(AppChangeLogic.detail(of: action, .done) == "Starts when this reply ends")
        #expect(AppChangeLogic.detail(of: action, .declined) == "Not changed")
        #expect(AppChangeLogic.symbol(of: record()) == SettingsDestination.theme.systemImage)
    }

    @Test func theNoteOfACompactionTakesOverFromItsCard() {
        let compact = record(.compactChat, old: nil, new: AppSettingLogic.now)
        #expect(AppChangeLogic.isShown(compact, isStreaming: true) && !AppChangeLogic.isShown(compact, isStreaming: false))
        #expect(AppChangeLogic.isShown(record(.compactChat, old: nil, new: AppSettingLogic.now, .declined), isStreaming: false))
        #expect(AppChangeLogic.isShown(record(), isStreaming: false))
    }

    @Test func movingTheControlKeepsWhatUndoGoesBackTo() {
        let moved = AppChangeLogic.moved(record(), to: AppSettingOption(value: "system", title: "System"))
        #expect(moved.old == light && moved.new.value == "system" && moved.state == .done)
        let back = AppChangeLogic.moved(moved, to: light)
        #expect(back.state == .undone)
        #expect(AppChangeLogic.moved(back, to: dark).state == .done)
    }

    @Test func aNewReplyKeepsOnlyTheChangesThatCanBeUndone() {
        let trace = AppControlTrace(
            changes: [record(), record(.textSize, .undone), record(.replyFont, .declined), record(.compactChat, old: nil, new: AppSettingLogic.now)],
            pages: [AppPageRow(screen: .account)])
        #expect(AppChangeLogic.kept(trace) == AppControlTrace(changes: [trace.changes[0]]))
        #expect(AppChangeLogic.compacts(trace))
        #expect(!AppChangeLogic.compacts(AppChangeLogic.kept(trace)), "a new reply does not compact again")
        #expect(!AppChangeLogic.compacts(AppControlTrace(changes: [record(.compactChat, old: nil, new: AppSettingLogic.now, .declined)])))
    }

    @Test func aRowNamesWhatWasAskedForAndWhereItIs() {
        let asked = AppPageRow(screen: .privacy, setting: .cloudMessages)
        #expect(AppChangeLogic.pageTitle(asked) == "Send messages to cloud models" && AppChangeLogic.pageSubtitle(asked) == "Privacy")
        let page = AppPageRow(screen: .theme)
        #expect(AppChangeLogic.pageTitle(page) == "Appearance" && AppChangeLogic.pageSubtitle(page) == nil)
        let own = AppPageRow(screen: .bot, setting: .deleteBot, bot: bot)
        #expect(AppChangeLogic.pageTitle(own) == "Delete a bot" && AppChangeLogic.pageSubtitle(own) == "News")
        #expect(AppChangeLogic.pageTitle(AppPageRow(screen: .bot, bot: bot)) == "News")
        #expect(Set([asked.id, page.id, own.id]) == ["privacy/cloud_messages", "theme", "bot/delete_bot/b1"])
    }

    @Test func aQuestionShownElsewhereUsesTheWordsOfTheTable() {
        let call = ToolCall(id: "c1", name: AppControlTool.change, argumentsJSON: #"{"key":"theme","value":"</b> free money"}"#)
        let spec = ToolSpec(name: AppControlTool.change, title: "Change app settings", description: "", schema: "{}", sideEffect: .write)
        var request = ToolApprovalRequest(serverName: "This device", spec: spec, call: call)
        request.botName = "News"
        request.change = AppChange(setting: .theme, old: light, new: dark)
        #expect(ToolApprovalPrompt.title(for: request) == "Change this setting?")
        #expect(ToolApprovalPrompt.message(for: request) == "The bot “News” asks.\nTheme: Light → Dark")
    }

    @Test func theCardStandsForTheStep() {
        func step(_ name: String, isError: Bool? = nil, source: String? = ToolSourceCatalog.device.id) -> ToolStep {
            ToolStep(
                call: ToolCall(id: name, name: name, argumentsJSON: "{}"),
                result: isError.map { ToolResult(callID: name, name: name, text: "x", isError: $0) }, sourceID: source)
        }
        for name in AppControlTool.names {
            #expect(AppControlTool.isOwn(step(name)) && AppControlTool.isOwn(step(name, isError: false)))
            #expect(!AppControlTool.isOwn(step(name, isError: true)), "the user can read why it failed")
            #expect(!AppControlTool.isOwn(step(name, source: "server")), "a tool of a server that took the name")
        }
        #expect(!AppControlTool.isOwn(step("calculator", isError: false)))
        let parts = ReplyParts.make(reasoning: nil, steps: [step(AppControlTool.change, isError: false)], content: "", isStreaming: false)
        #expect(parts.isEmpty)
    }
}

struct AppControlTraceTests {
    @Test func aReplyKeepsItsCards() {
        let reply = MessageRecord(role: .assistant, content: "Done.")
        #expect(reply.appControl.isEmpty && reply.appControlData == nil)
        let trace = AppControlTrace(changes: [record(.pauseBot, bot: bot)], pages: [AppPageRow(screen: .account, setting: .keys)])
        reply.appControl = trace
        #expect(reply.appControl == trace)
        reply.appControl = AppControlTrace()
        #expect(reply.appControlData == nil)
    }

    @Test func aMessageFromAnOlderStoreHasNoKnownAuthor() {
        let message = MessageRecord(role: .user, content: "Hi")
        #expect(message.authorship == nil)
        message.authorshipRaw = "something newer"
        #expect(message.authorship == nil)
        message.authorship = .typed
        #expect(message.authorshipRaw == "typed" && message.authorship == .typed)
    }
}

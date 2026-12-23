import Foundation
import Testing
@testable import AnyRouter

private func model(
    _ id: String, _ source: ModelSource, name: String? = nil, input: Decimal? = nil, output: Decimal? = nil, billing: CloudBilling? = .credits
) -> ModelDescriptor {
    var model = ModelDescriptor(
        id: id, source: source, displayName: name ?? id, contextLength: nil, capabilities: [.chat, .tools], sizeBytes: nil, isInstalled: true)
    if source == .anyrouter, let billing {
        model.cloud = CloudInfo(
            pricing: CloudPricing(input: input, output: output, cacheRead: nil, billing: billing), availability: .usable,
            supportsVision: false, supportsReasoning: false)
    }
    return model
}

struct AppSettingLogicTests {
    /// The list the owner agreed to. A new setting has to be put in one of these on purpose.
    @Test func eachSettingHasTheLevelOfThePlan() {
        let local = AppSettingOption(value: "gguf/small", title: "Small")
        let cloud = AppSettingOption(value: "anyrouter/auto", title: "Auto", place: .anyRouter)
        let apple = AppSettingOption(value: "apple/cloud", title: "Apple", place: .apple)
        let on = AppSettingLogic.on
        let direct: [(AppSetting, AppSettingOption)] = [
            (.theme, AppSettingOption(value: "dark", title: "Dark")), (.textSize, AppSettingLogic.textSizes[3]),
            (.replyFont, AppSettingOption(value: "serif", title: "Serif")), (.readAloud, on), (.responseDetails, on),
            (.compactChat, AppSettingLogic.now), (.pauseBot, AppSettingLogic.paused), (.chatModel, local), (.chatTools, AppSettingLogic.chat),
        ]
        for (setting, value) in direct {
            #expect(setting.level(for: value, inBotChat: false) == .direct, "\(setting.rawValue)")
            #expect(setting.level(for: value, inBotChat: true) == .direct, "\(setting.rawValue) in the chat of a bot")
        }
        #expect(AppSetting.chatModel.level(for: cloud, inBotChat: false) == .confirm, "costs credit and sends the chat out")
        #expect(AppSetting.chatModel.level(for: apple, inBotChat: false) == .confirm, "sends the chat out")
        #expect(AppSetting.chatModel.level(for: nil, inBotChat: false) == .confirm, "a model that is not known")
        #expect(AppSetting.chatTools.level(for: AppSettingLogic.task, inBotChat: false) == .confirm, "more access")
        #expect(AppSetting.chatTools.level(for: AppSettingLogic.task, inBotChat: true) == .byHand, "a bot does not raise its own access")
    }

    @Test func moneyAccessDataAndDeletingAreOnlyDoneByHand() {
        let byHand: Set<AppSetting> = [
            .cloudMessages, .diagnostics, .account, .keys, .toolServers, .approvals, .deleteBot, .botLimits, .deleteChats, .deleteMemories,
            .deleteModels, .modelCatalog, .permissions,
        ]
        #expect(Set(AppSetting.allCases.filter(\.isByHand)) == byHand)
        for setting in byHand {
            for value in [nil, AppSettingLogic.on, AppSettingLogic.off, AppSettingLogic.now] {
                #expect(setting.level(for: value, inBotChat: false) == .byHand, "\(setting.rawValue)")
            }
        }
    }

    @Test func eachSettingSaysItsNameAndPage() {
        #expect(Set(AppSetting.allCases.map(\.title)).count == AppSetting.allCases.count)
        #expect(AppSetting.allCases.allSatisfy { !$0.phrases.isEmpty })
        #expect(AppSetting.allCases.filter { !$0.hasPage } == [.chatTools, .compactChat])
        #expect(AppSetting.textSize.screen.destination == .responseCustomization)
        #expect(AppSetting.readAloud.screen.destination == .localModels)
        #expect(AppSetting.chatModel.screen == .chatModel)
        #expect(AppSetting.deleteBot.screen == .bot)
        #expect(AppSetting.cloudMessages.screen.destination == .privacy)
        #expect(AppSetting.account.screen.destination == nil, "the first page of Settings")
        #expect(AppSetting.approvals.screen.destination == .integrations)
        #expect(AppSetting.deleteMemories.screen.destination == .memory)
        #expect(AppSetting.permissions.screen == .iosSettings)
        #expect(AppSetting.theme.screen.destination == .theme)
    }

    @Test func aPageOfSettingsHasTheNameItHasThere() {
        for screen in AppScreen.allCases {
            guard let destination = screen.destination else { continue }
            #expect(screen.title == destination.title && screen.symbol == destination.systemImage)
        }
        let others = AppScreen.allCases.filter { $0.destination == nil }
        #expect(others.map(\.title) == ["Settings", "Choose Model", "Bots", "Bot", "iOS Settings"])
        #expect(others.map(\.symbol) == ["person.crop.circle", "cpu", "wand.and.stars", "wand.and.stars", "gear"])
        #expect(!AppScreen.named.contains(.bot) && AppScreen.named.count == AppScreen.allCases.count - 1)
    }

    @Test func aTextSizeHasANameForEachStep() {
        #expect(AppSettingLogic.textSizes.count == ReplyText.steps.count)
        for step in ReplyText.steps { #expect(AppSettingLogic.textStep(AppSettingLogic.textSize(step: step).value) == step) }
        #expect(AppSettingLogic.textSize(step: ReplyText.defaultStep).value == "default")
        #expect(AppSettingLogic.textSize(step: 99).value == "largest")
        #expect(AppSettingLogic.textStep("huge") == nil)
    }

    @Test func aValueIsNeverGuessed() {
        let options = [
            AppSettingOption(value: "a/1", title: "Same"), AppSettingOption(value: "a/2", title: "Same"), AppSettingOption(value: "b", title: "Other"),
        ]
        #expect(AppSettingLogic.parse("A/2", from: options)?.value == "a/2")
        #expect(AppSettingLogic.parse("other", from: options)?.value == "b")
        #expect(AppSettingLogic.parse("same", from: options) == nil, "two have that title")
        #expect(AppSettingLogic.parse("oth", from: options) == nil)
        #expect(AppSettingLogic.parse("", from: options) == nil)
    }

    @Test func aModelSaysWhereItRunsAndWhatItCosts() {
        let paid = AppSettingLogic.option(for: model("anyrouter/a", .anyrouter, name: "A\nmodel", input: 0.5, output: 2))
        #expect(paid == AppSettingOption(value: "anyrouter/a", title: "A model", place: .anyRouter, inputPrice: "$0.5", outputPrice: "$2"))
        let free = AppSettingLogic.option(for: model("anyrouter/b", .anyrouter, input: 0, output: 0))
        #expect(free.inputPrice == "Free" && free.outputPrice == "Free")
        #expect(AppSettingLogic.option(for: model("anyrouter/c", .anyrouter, billing: nil)).outputPrice == nil)
        #expect(AppSettingLogic.option(for: model("gguf/small", .gguf)).place == .device)
        #expect(AppSettingLogic.option(for: model(ApplePCCLogic.modelID, .apple)).place == .apple)
    }

    @Test func aListIsCutAndSaysSo() {
        #expect(AppSettingLogic.listing(AppSettingLogic.onOff) == "on, off")
        #expect(AppSettingLogic.listing(AppSettingLogic.textSizes, limit: 2) == "smallest, small, and 4 more")
        let models = [
            model("gguf/small", .gguf, name: "Small"), model("anyrouter/free", .anyrouter, name: "Free one", input: 0, output: 0),
            model("anyrouter/paid", .anyrouter, name: "Paid", input: 1, output: 3),
        ]
        #expect(AppSettingLogic.listing(models.map(AppSettingLogic.option)) ==
            "gguf/small (Small), anyrouter/free (Free one, Free), anyrouter/paid (Paid, $1 in, $3 out)")
    }

    @Test func modelsAreListedFromTheCheapest() {
        let models = [
            model("anyrouter/unknown", .anyrouter, billing: nil), model("anyrouter/no-output", .anyrouter, input: 1),
            model("anyrouter/dear", .anyrouter, input: 1, output: 9), model("anyrouter/cheap", .anyrouter, input: 1, output: 2),
            model("anyrouter/free", .anyrouter, input: 0, output: 0), model("gguf/b", .gguf), model("gguf/a", .gguf),
        ]
        #expect(AppSettingLogic.byPrice(models).map(\.id) == [
            "gguf/b", "gguf/a", "anyrouter/free", "anyrouter/cheap", "anyrouter/dear", "anyrouter/unknown", "anyrouter/no-output",
        ])
    }

    @Test(arguments: [
        ("Make the text bigger, please", AppSetting.textSize), ("cho chữ to hơn", .textSize), ("Turn on dark mode!", .theme),
        ("bật chế độ tối", .theme), ("use a cheaper model here", .chatModel), ("đổi mô hình khác", .chatModel),
        ("Read your answers out loud", .readAloud), ("turn off tools", .chatTools), ("task mode please", .chatTools), ("pause my news bot", .pauseBot),
        ("tạm dừng bot tin tức", .pauseBot), ("sign out", .account), ("show my API key", .keys), ("compact this chat", .compactChat),
        ("use a serif font", .replyFont), ("delete my chats", .deleteChats),
    ])
    func wordsPointAtASetting(question: String, setting: AppSetting) {
        #expect(AppSettingLogic.matches(in: question).first == setting)
    }

    @Test(arguments: ["hello", "What is the weather in Hanoi?", "Fix my tools list", "I read a lot", "", "a fontaine", "mcpx"])
    func otherQuestionsPointAtNothing(question: String) {
        #expect(AppSettingLogic.matches(in: question).isEmpty)
    }

    @Test func matchesPutTheClosestFirstAndStop() {
        let all = AppSetting.allCases.map { $0.phrases[0] }.joined(separator: ". ")
        #expect(AppSettingLogic.matches(in: all).count == AppSettingLogic.maxMatches)
        #expect(AppSettingLogic.matches(in: "theme or a pause").first == .theme, "as many letters: the order of the table")
        #expect(AppSettingLogic.matches(in: "dark mode, dark theme and pause") == [.theme, .pauseBot])
        let decomposed = "bật chế độ tối".decomposedStringWithCanonicalMapping
        #expect(AppSettingLogic.matches(in: decomposed) == [.theme])
    }
}

struct MessageAuthorshipTests {
    private let long = String(repeating: "x", count: MessageAuthorship.pasteLength)

    @Test func manyLettersAtOnceWereNotTyped() {
        #expect(MessageAuthorship.isPaste(from: "", to: long))
        #expect(MessageAuthorship.isPaste(from: "Sum up: ", to: "Sum up: " + long))
        #expect(MessageAuthorship.isPaste(from: "a b", to: "a \(long)b"))
        #expect(MessageAuthorship.isPaste(from: "a selection that is replaced", to: "a \(long) replaced"), "also over a selection")
    }

    @Test func aTextThatHidesBehindOneLetterWasNotTyped() {
        let tags = String(String.UnicodeScalarView((0..<UInt32(MessageAuthorship.pasteLength)).compactMap { Unicode.Scalar(0xE0041 + $0) }))
        #expect(("ok" + tags).count == 2)
        #expect(MessageAuthorship.isPaste(from: "", to: "ok" + tags))
    }

    @Test func typingAndDeletingAreTheUsersOwn() {
        #expect(!MessageAuthorship.isPaste(from: "make the text bigger, pleas", to: "make the text bigger, please"))
        #expect(!MessageAuthorship.isPaste(from: "", to: String(long.dropLast())))
        #expect(!MessageAuthorship.isPaste(from: long + long + "a", to: long + "a"))
        #expect(!MessageAuthorship.isPaste(from: long, to: long))
        #expect(!MessageAuthorship.isPaste(from: long, to: ""))
    }
}

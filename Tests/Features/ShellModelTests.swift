import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct ShellModelTests {
    @Test func newBotFromTheQuickListOpensBotsAndAsksOnce() {
        let phone = ShellModel()
        phone.hasSettingsTab = true
        phone.requestNewBot()
        #expect(phone.selectedTab == .bots && phone.agentPath.isEmpty)
        let first = phone.takeNewBotRequest()
        let second = phone.takeNewBotRequest()
        #expect(first && !second, "one form for one request")

        let pad = ShellModel()
        pad.requestNewBot()
        #expect(pad.padArea == .bots && !pad.isAgentsPresented, "beside the sidebar, not in a sheet")
        #expect(pad.wantsNewBot)
    }

    @Test func newChatClearsTheSelection() {
        let shell = ShellModel()
        shell.select(threadID: UUID())
        shell.newChat()
        #expect(shell.selectedThreadID == nil)
    }

    @Test func browseModelsWaitsUntilThePickerHasDismissed() {
        let shell = ShellModel()
        shell.isModelPickerPresented = true
        shell.browseModels()
        #expect(shell.openHubAfterPicker)
        #expect(!shell.isSettingsPresented)
        shell.isModelPickerPresented = false
        shell.openHubAfterPickerDismissed()
        #expect(shell.isSettingsPresented && shell.settingsDestination == .localModels)
        #expect(!shell.openHubAfterPicker)
    }

    /// On iPhone, On-Device Models is a page of the Settings tab. A sheet that stays up would cover it.
    @Test func localModelsOpensInSettingsAndNoSheetCoversIt() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.open(.extract)
        shell.openModels()
        #expect(shell.selectedTab == .settings && shell.settingsDestination == .localModels && shell.routeSheet == nil)
        let chat = UUID()
        shell.selectedThreadID = chat
        shell.useTheApp()
        #expect(shell.selectedTab == .chats && shell.isChatOpen && shell.selectedThreadID == chat, "Use the app leads back to the chat")
    }

    @Test func dismissingThePickerWithoutBrowseLeavesTheHubClosed() {
        let shell = ShellModel()
        shell.openHubAfterPickerDismissed()
        #expect(!shell.isSettingsPresented && shell.settingsDestination == nil)
    }

    @Test func appsIsASheetThatReplacesAnotherAndIsDismissedByPickingAThread() {
        let shell = ShellModel()
        shell.open(.apps)
        #expect(shell.isAppsPresented && !shell.isArtifactsPresented)
        shell.open(.artifacts)
        #expect(shell.isArtifactsPresented && !shell.isAppsPresented)
        shell.open(.apps)
        shell.select(threadID: UUID())
        #expect(!shell.isAppsPresented)
        shell.open(.apps)
        shell.newChat()
        #expect(!shell.isAppsPresented)
    }

    @Test func agentsIsASheetAndOpeningAnAgentsChatDismissesIt() {
        let shell = ShellModel()
        shell.open(.agents)
        #expect(shell.isAgentsPresented)
        let chat = UUID()
        shell.select(threadID: chat)
        #expect(!shell.isAgentsPresented)
        #expect(shell.selectedThreadID == chat)
        shell.open(.agents)
        shell.open(.apps)
        #expect(!shell.isAgentsPresented && shell.isAppsPresented)
        shell.isAgentsPresented = true
        shell.isAgentsPresented = false
        #expect(shell.routeSheet == nil)
    }

    @Test func artifactsIsASheetThatReplacesAppsAndIsDismissedByPickingAThread() {
        let shell = ShellModel()
        shell.open(.apps)
        shell.open(.artifacts)
        #expect(shell.isArtifactsPresented && !shell.isAppsPresented)
        shell.select(threadID: UUID())
        #expect(!shell.isArtifactsPresented)
        shell.open(.artifacts)
        shell.newChat()
        #expect(!shell.isArtifactsPresented)
        shell.open(.artifacts)
        shell.useTheApp()
        #expect(!shell.isArtifactsPresented)
    }

    @Test func readTextOpensPaperWithItsPhotosOnceAndEveryOtherPlaceClosesIt() {
        let shell = ShellModel()
        shell.presentPaper(images: [Data([1]), Data([2])])
        #expect(shell.isPaperPresented && !shell.isAppsPresented)
        #expect(shell.takePaperSeed() == [Data([1]), Data([2])])
        #expect(shell.takePaperSeed().isEmpty)

        shell.open(.apps)
        #expect(!shell.isPaperPresented && shell.isAppsPresented)
        shell.presentPaper(images: [])
        shell.newChat()
        #expect(!shell.isPaperPresented)
        shell.presentPaper(images: [])
        shell.select(threadID: UUID())
        #expect(!shell.isPaperPresented)
        shell.presentPaper(images: [])
        shell.useTheApp()
        #expect(!shell.isPaperPresented)
        shell.presentPaper(images: [])
        shell.start(InboundChat(text: "page", presetID: nil, sendNow: false))
        #expect(!shell.isPaperPresented, "Send to Chat leaves Paper for the new chat")
    }

    @Test func decideAboutOpensTheAppsSheetWithTheTextUntilItIsTaken() {
        let shell = ShellModel()
        shell.decide(about: "Should I reply?")
        #expect(shell.isAppsPresented && shell.decisionDraft == "Should I reply?")
        #expect(shell.takeDecisionDraft() == "Should I reply?")
        #expect(shell.takeDecisionDraft() == nil)
    }

    @Test func toggleSidebarCommandBumpsTheRequest() {
        let shell = ShellModel()
        let before = shell.sidebarToggleRequest
        shell.requestSidebarToggle()
        shell.requestSidebarToggle()
        #expect(shell.sidebarToggleRequest == before + 2)
    }

    @Test func findChatsOpensTheSidebarOfAWideWindowBeforeItsSearchField() {
        let shell = ShellModel()
        shell.isArchiveOpen = true
        shell.presentSearch()
        #expect(shell.sidebarOpenRequest == 1 && !shell.isArchiveOpen)
        #expect(!shell.isSearchPresented, "a field that is not on screen yet takes no focus")
    }

    @Test func whereTheListHasTheSearchFieldTheCommandGoesToThatListFirst() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.selectedTab = .apps
        shell.isArchiveOpen = true
        shell.presentSearch()
        #expect(shell.isSearchPresented && shell.selectedTab == .chats)
        #expect(!shell.isChatOpen && !shell.isArchiveOpen, "the list itself, not a page over it")
        shell.layoutChanged(isRegular: true)
        #expect(!shell.isSearchPresented, "the wide window has a field of its own")
    }

    @Test func aChatOfTheArchiveGoesBackToItAndANewChatDoesNot() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.isChatOpen = false
        shell.isArchiveOpen = true
        shell.openFromSearch(threadID: UUID())
        #expect(shell.isChatOpen && shell.isArchiveOpen)
        shell.newChat()
        #expect(shell.isChatOpen && !shell.isArchiveOpen)
    }

    @Test func openingAThreadFromSearchClosesTheSearch() {
        let shell = ShellModel()
        let id = UUID()
        shell.isSearchPresented = true
        shell.openFromSearch(threadID: id)
        #expect(shell.selectedThreadID == id)
        #expect(!shell.isSearchPresented)
    }

    @Test func eachRouteSheetFlagReadsAndWritesTheOneSheetThatIsUp() {
        let shell = ShellModel()
        shell.isArtifactsPresented = true
        shell.isAppsPresented = true
        #expect(shell.isAppsPresented && !shell.isArtifactsPresented, "A second sheet replaces the first")
        shell.isArtifactsPresented = false
        #expect(shell.isAppsPresented, "Closing a sheet that is not up leaves the one that is")
        shell.isExtractPresented = true
        shell.isArtifactsPresented = true
        shell.isPaperPresented = true
        #expect(shell.isPaperPresented && !shell.isExtractPresented && !shell.isArtifactsPresented && !shell.isAppsPresented)
        shell.isPaperPresented = false
        #expect(shell.routeSheet == nil)
        shell.open(.artifacts)
        shell.open(.chat)
        #expect(shell.routeSheet == nil)
    }

    @Test func settingsIsASheetNotARoute() {
        let shell = ShellModel()
        shell.presentSettings()
        #expect(shell.isSettingsPresented)
        #expect(!shell.isArtifactsPresented)
    }

    @Test func withASettingsTabSettingsOpensTheTabNotASheet() {
        let shell = ShellModel()
        shell.hasSettingsTab = true
        shell.presentSettings(destination: .presets)
        #expect(shell.selectedTab == .settings)
        #expect(!shell.isSettingsPresented, "a sheet over the Settings tab would show Settings twice")
        #expect(shell.settingsDestination == .presets)
    }

    @Test func useTheAppClosesTheSheetsOverTheChat() {
        let shell = ShellModel()
        shell.isArtifactsPresented = true
        shell.isSettingsPresented = true
        shell.isModelPickerPresented = true
        shell.useTheApp()
        #expect(!shell.isArtifactsPresented)
        #expect(!shell.isSettingsPresented)
        #expect(!shell.isModelPickerPresented)
    }

    @Test func settingsCanOpenOnAPageAndAnotherOpenForgetsIt() {
        let shell = ShellModel()
        shell.presentSettings(destination: .presets)
        #expect(shell.settingsDestination == .presets)
        shell.presentSettings()
        #expect(shell.settingsDestination == nil, "Settings opened from the sidebar starts on its list")
    }

    @Test func deletingSelectedThreadResetsSelection() {
        let shell = ShellModel()
        let id = UUID()
        shell.select(threadID: id)
        shell.threadDeleted(UUID())
        #expect(shell.selectedThreadID == id)
        shell.threadDeleted(id)
        #expect(shell.selectedThreadID == nil)
    }

    @Test func theCompactRootOpensOnTheChatsTabWithTheChatShown() {
        let shell = ShellModel()
        #expect(shell.selectedTab == .chats)
        #expect(shell.isChatOpen)
    }

    @Test func choosingAChatOrANewChatBringsTheChatBackFromAnotherTabOrTheList() {
        let shell = ShellModel()
        shell.selectedTab = .settings
        shell.isChatOpen = false
        shell.select(threadID: UUID())
        #expect(shell.selectedTab == .chats && shell.isChatOpen)
        shell.selectedTab = .apps
        shell.isChatOpen = false
        shell.newChat()
        #expect(shell.selectedTab == .chats && shell.isChatOpen)
    }

    @Test func archivingTheOpenChatFromTheListLeavesTheListShown() {
        let shell = ShellModel()
        let id = UUID()
        shell.select(threadID: id)
        shell.isChatOpen = false
        shell.threadArchived(id)
        #expect(shell.selectedThreadID == nil)
        #expect(!shell.isChatOpen)
    }

    // MARK: - iPad window

    @Test func anAreaTakesThePlaceOfTheChatUntilAChatIsPicked() {
        let shell = ShellModel(), id = UUID()
        shell.select(threadID: id)
        #expect(shell.sidebarItem == .chat(id))
        shell.agentPath = [.agent("a")]
        shell.open(.artifacts)
        shell.pick(.area(.bots))
        #expect(shell.padArea == .bots && shell.sidebarItem == .area(.bots), "the row of the area is highlighted, not the chat")
        #expect(shell.routeSheet == nil && shell.agentPath.isEmpty, "Bots starts on its list")
        shell.pick(.chat(id))
        #expect(shell.padArea == nil && shell.selectedThreadID == id)
        shell.pick(.area(.artifacts))
        shell.newChat()
        #expect(shell.padArea == nil && shell.sidebarItem == nil)
    }

    /// The sidebar of an upright iPad floats over the window and closes on a pick, also of what is open already.
    @Test func everyPickIsCounted() {
        let shell = ShellModel(), id = UUID()
        var last = shell.pickCount
        for pick in [{ shell.pick(.chat(id)) }, { shell.pick(.chat(id)) }, { shell.pick(.area(.apps)) }, { shell.newChat() }, { shell.newChat() }] {
            pick()
            #expect(shell.pickCount > last)
            last = shell.pickCount
        }
    }

    @Test func archivingTheLastChatFromTheSidebarLeavesTheAreaOpen() {
        let shell = ShellModel(), id = UUID()
        shell.select(threadID: id)
        shell.pick(.area(.apps))
        shell.threadArchived(id)
        #expect(shell.selectedThreadID == nil && shell.padArea == .apps)
    }

    @Test func aBotsPageOpensOverAChatAndInPlaceWhereBotsIsOpen() {
        let shell = ShellModel()
        shell.openAgents([.agent("a")])
        #expect(shell.isAgentsPresented)
        shell.pick(.area(.bots))
        shell.openAgents([.agent("b")])
        #expect(shell.routeSheet == nil && shell.agentPath == [.agent("b")])
    }

    /// The picker hangs on the chat, so over an area the command did nothing until the user went back.
    @Test func chooseModelBringsTheChatBackFirst() {
        let shell = ShellModel(), id = UUID()
        shell.chooseModel()
        #expect(shell.isModelPickerPresented)
        shell.isModelPickerPresented = false
        shell.select(threadID: id)
        shell.pick(.area(.apps))
        shell.chooseModel()
        #expect(shell.padArea == nil && shell.selectedThreadID == id)
        #expect(!shell.isModelPickerPresented, "the chat presents it once it is on screen")
        let asked = shell.takeChooseModelRequest(), askedAgain = shell.takeChooseModelRequest()
        #expect(asked && !askedAgain)
    }

    @Test func chooseModelInTheTabs() {
        let (shell, chat) = shellWithBot()
        shell.selectedTab = .apps
        shell.chooseModel()
        let asked = shell.takeChooseModelRequest()
        #expect(asked && shell.selectedTab == .chats && shell.isChatOpen)
        shell.select(threadID: chat)
        shell.chooseModel()
        #expect(shell.isModelPickerPresented, "a bot's chat is a chat too")
    }

    @Test(arguments: [true, false])
    func chooseModelOnTheChatsTab(isChatOpen: Bool) {
        let shell = ShellModel()
        shell.hasSettingsTab = true
        shell.selectedTab = .chats
        shell.isChatOpen = isChatOpen
        shell.chooseModel()
        #expect(shell.isModelPickerPresented == isChatOpen, "the picker hangs on the chat, so the list opens the chat first")
        let asked = shell.takeChooseModelRequest()
        #expect(asked == !isChatOpen && shell.selectedTab == .chats && shell.isChatOpen)
    }

    @Test func chooseModelWaitsForNoSheet() {
        let shell = ShellModel()
        shell.open(.artifacts)
        shell.chooseModel()
        #expect(!shell.isModelPickerPresented && shell.isArtifactsPresented)
        shell.open(.chat)
        shell.presentSettings()
        shell.chooseModel()
        #expect(!shell.isModelPickerPresented)
    }

    @Test(arguments: [(.bots, .bots), (.tasks, .tasks), (.apps, .apps), (.artifacts, .apps)] as [(PadArea, RootTab)])
    func aWindowThatGetsNarrowKeepsItsArea(area: PadArea, tab: RootTab) {
        let shell = ShellModel()
        shell.pick(.area(area))
        shell.layoutChanged(isRegular: false)
        #expect(shell.selectedTab == tab && shell.padArea == nil)
        shell.layoutChanged(isRegular: true)
        #expect(shell.padArea == PadArea(tab: tab) && shell.selectedTab == .chats)
    }

    @Test func settingsMovesBetweenItsTabAndItsSheet() {
        let shell = ShellModel()
        shell.presentSettings()
        shell.layoutChanged(isRegular: false)
        #expect(shell.selectedTab == .settings && !shell.isSettingsPresented)
        shell.layoutChanged(isRegular: true)
        #expect(shell.isSettingsPresented && shell.padArea == nil)
    }

    @Test func aWindowThatGetsNarrowShowsTheChatThatWasOpen() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.isChatOpen = false
        shell.layoutChanged(isRegular: true)
        shell.layoutChanged(isRegular: false)
        #expect(shell.selectedTab == .chats && shell.isChatOpen, "the wide window showed the chat, not only the list")
    }

    @Test func anUprightOrSmallWindowIsNarrow() {
        #expect(PadLayoutLogic.isNarrow(CGSize(width: 1032, height: 1376)), "13-inch iPad upright")
        #expect(PadLayoutLogic.isNarrow(CGSize(width: 800, height: 700)), "a small Stage Manager window")
        #expect(!PadLayoutLogic.isNarrow(CGSize(width: 1133, height: 744)), "iPad mini on its side")
    }

    // MARK: - Bots

    /// A compact window whose bot "a" has the chat that is returned.
    private func shellWithBot() -> (shell: ShellModel, chat: UUID) {
        let shell = ShellModel(), chat = UUID()
        shell.agentOfChat = { $0 == chat ? "a" : nil }
        shell.layoutChanged(isRegular: false)
        return (shell, chat)
    }

    @Test func botsIsATabWhereThereAreTabs() {
        let (shell, _) = shellWithBot()
        shell.open(.apps)
        shell.open(.agents)
        #expect(shell.selectedTab == .bots && shell.routeSheet == nil, "no sheet over the tab")
    }

    /// Whatever opens it: the list, a notification, a search. Only one tab may hold the chat screen.
    @Test func aBotsChatOpensInTheBotsTabWithBackToTheList() {
        let (shell, chat) = shellWithBot()
        shell.select(threadID: chat)
        #expect(shell.selectedTab == .bots && shell.agentPath == [.chat("a")])
        #expect(shell.selectedThreadID == chat && !shell.isChatOpen)
        shell.select(threadID: UUID())
        #expect(shell.selectedTab == .chats && shell.isChatOpen && shell.agentPath.isEmpty, "a plain chat takes the chat screen back")
        shell.launched(restoring: nil, backgroundedAt: nil, now: Date(), delay: .never)
        shell.selectedThreadID = nil
        shell.launched(restoring: chat, backgroundedAt: nil, now: Date(), delay: .never)
        #expect(shell.selectedTab == .bots && shell.agentPath == [.chat("a")], "a launch opens it there too")
    }

    @Test func aBotsChatFoundBySearchOpensOnceTheSearchHasClosed() async throws {
        let (shell, chat) = shellWithBot()
        shell.isChatOpen = false
        shell.isSearchPresented = true
        shell.openFromSearch(threadID: chat)
        #expect(!shell.isSearchPresented && shell.selectedTab == .chats, "the search closes first")
        for _ in 0..<50 where shell.selectedTab != .bots { try await Task.sleep(for: .milliseconds(100)) }
        #expect(shell.selectedTab == .bots && shell.agentPath == [.chat("a")])
    }

    @Test func aChatOpenedFromABotsPageGoesBackToThatPage() {
        let (shell, chat) = shellWithBot()
        shell.openAgents([.agent("a")])
        shell.select(threadID: chat)
        #expect(shell.agentPath == [.agent("a"), .chat("a")])
        shell.agentPath.append(.agent("a"))
        shell.select(threadID: chat)
        #expect(shell.agentPath == [.agent("a"), .chat("a")], "the chat that is open already is not opened twice")
        shell.openAgents([.agent("b"), .memory("b"), .runs("b"), .run(agentID: "b", runID: "r")])
        shell.select(threadID: chat)
        #expect(shell.agentPath == [.chat("a")], "the pages of another bot are not behind it")
    }

    @Test func thePagesOfAChannelAreNotBehindTheChatOfABot() {
        let (shell, chat) = shellWithBot()
        shell.openAgents([
            .channel("c"), .channelPage("c"), .channelMember(channelID: "c", botID: "a"), .channelLimits("c"), .channelRequest("r"),
            .channelWork("t"), .agent("a"),
        ])
        shell.select(threadID: chat)
        #expect(shell.agentPath == [.agent("a"), .chat("a")])
    }

    @Test func theHeaderOfABotsChatOpensItsPageWithBackToTheChat() {
        let (shell, chat) = shellWithBot()
        shell.select(threadID: chat)
        shell.openBotPage("a")
        #expect(shell.agentPath == [.chat("a"), .agent("a")])
        shell.openAgents([.agent("a")])
        shell.select(threadID: chat)
        shell.openBotPage("a")
        #expect(shell.agentPath == [.agent("a")], "a chat opened from the page goes back to it, not to a second one")
        shell.select(threadID: chat)
        shell.layoutChanged(isRegular: true)
        shell.openBotPage("a")
        #expect(shell.isAgentsPresented && shell.agentPath == [.agent("a")], "a wide window shows the page over the chat")
    }

    @Test func aWideWindowShowsBotsAsASheetAndTheirChatsBesideTheSidebar() {
        let (shell, chat) = shellWithBot()
        shell.openAgents([.agent("a")])
        shell.select(threadID: chat)
        shell.layoutChanged(isRegular: true)
        #expect(shell.agentPath == [.agent("a")], "the wide window has the chat in its detail")
        shell.select(threadID: chat)
        #expect(shell.isChatOpen && shell.agentPath == [.agent("a")])
        shell.layoutChanged(isRegular: false)
        #expect(shell.selectedTab == .bots && shell.agentPath == [.agent("a"), .chat("a")], "a narrow window has it in the Bots tab again")
        shell.layoutChanged(isRegular: true)
        #expect(shell.padArea == nil, "the chat, not the list of bots")
        shell.openAgents([])
        #expect(shell.isAgentsPresented)
        shell.layoutChanged(isRegular: false)
        #expect(!shell.isAgentsPresented && shell.selectedTab == .bots, "the sheet becomes the tab")
    }

    /// The Bots tab must not keep an empty chat screen where the deleted chat was.
    @Test func deletingTheOpenChatOfABotGoesBackToItsPage() {
        let (shell, chat) = shellWithBot()
        shell.openAgents([.agent("a")])
        shell.select(threadID: chat)
        shell.threadDeleted(UUID())
        #expect(shell.agentPath == [.agent("a"), .chat("a")])
        shell.threadDeleted(chat)
        #expect(shell.selectedThreadID == nil && shell.agentPath == [.agent("a")])
    }

    @Test func theSidebarCommandFlipsBetweenTheChatAndItsList() {
        let (shell, chat) = shellWithBot()
        shell.toggleChatAndList()
        #expect(!shell.isChatOpen)
        shell.toggleChatAndList()
        #expect(shell.isChatOpen)
        shell.select(threadID: chat)
        shell.toggleChatAndList()
        #expect(shell.selectedTab == .bots && shell.agentPath.isEmpty)
        shell.toggleChatAndList()
        #expect(shell.agentPath == [.chat("a")])
    }

    @Test func aTaskOpensInItsTabOrBesideTheSidebar() {
        let phone = ShellModel()
        phone.hasSettingsTab = true
        phone.open(.artifacts)
        phone.openTask("t")
        #expect(phone.selectedTab == .tasks && phone.taskPath == ["t"] && phone.routeSheet == nil && phone.padArea == nil)
        let pad = ShellModel()
        pad.openTask("t")
        #expect(pad.padArea == .tasks && pad.selectedTab == .chats && pad.pickCount == 1)
        pad.layoutChanged(isRegular: false)
        #expect(pad.selectedTab == .tasks && pad.taskPath == ["t"], "the page stays open when the window gets narrow")
        pad.layoutChanged(isRegular: true)
        pad.pick(.area(.tasks))
        #expect(pad.taskPath.isEmpty, "a pick in the sidebar starts on the list")
        phone.taskDeleted("other")
        #expect(phone.taskPath == ["t"])
        phone.taskDeleted("t")
        #expect(phone.taskPath.isEmpty && phone.selectedTab == .tasks, "the page closes and the list stays")
    }

    @Test func everyTabHasATitleAndASymbol() {
        let titles = RootTab.allCases.map(\.title)
        #expect(titles == ["Chats", "Bots", "Apps", "Tasks", "Settings"])
        #expect(RootTab.allCases.allSatisfy { !$0.systemImage.isEmpty })
    }
}

import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct ShellModelTests {
    @Test func newBotFromTheQuickListOpensBotsAndAsksOnce() {
        let phone = ShellModel()
        phone.isCompact = true
        phone.requestNewBot()
        #expect(phone.isAgentsPresented && phone.agentPath.isEmpty)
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

    /// On iPhone, On-Device Models is a page of the Settings sheet. A route sheet that stays up would cover it.
    @Test func localModelsOpensInSettingsAndNoSheetCoversIt() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.open(.extract)
        shell.openModels()
        #expect(shell.isSettingsPresented && shell.settingsDestination == .localModels && shell.routeSheet == nil)
        let chat = UUID()
        shell.selectedThreadID = chat
        shell.useTheApp()
        #expect(shell.selectedTab == .chats && shell.selectedThreadID == chat, "Use the app leads back to the chat")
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

    /// The field is in the channels panel, which opens first and then focuses it.
    @Test func findChatsOpensTheChannelsOfANarrowWindow() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.open(.apps)
        shell.isArchiveOpen = true
        shell.presentSearch()
        #expect(shell.sidebarOpenRequest == 1 && shell.routeSheet == nil && !shell.isArchiveOpen)
        shell.isPanelOpen = true
        shell.isSearchPresented = true
        shell.isPanelOpen = false
        #expect(!shell.isSearchPresented, "a closed panel does not keep its search")
        shell.isSearchPresented = true
        shell.layoutChanged(isRegular: true)
        #expect(!shell.isSearchPresented, "the wide window has a field of its own")
    }

    @Test func theArchiveIsStillOpenAfterOneOfItsChatsAndNotAfterANewChat() {
        let shell = ShellModel()
        shell.isPanelOpen = true
        shell.isArchiveOpen = true
        shell.openFromSearch(threadID: UUID())
        #expect(!shell.isPanelOpen && shell.isArchiveOpen)
        shell.newChat()
        #expect(!shell.isArchiveOpen)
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

    @Test func whatOpensFromTheChannelsClosesThem() {
        let shell = ShellModel()
        shell.isCompact = true
        for open in [{ shell.presentSettings(destination: .presets) }, { shell.open(.apps) }, { shell.openAgents([]) }, { shell.newChat() }] {
            shell.isPanelOpen = true
            open()
            #expect(!shell.isPanelOpen)
        }
        #expect(shell.isSettingsPresented && shell.settingsDestination == .presets)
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

    @Test func choosingAChatOrANewChatBringsTheChatBackFromAnotherTab() {
        let shell = ShellModel()
        #expect(shell.selectedTab == .chats)
        shell.selectedTab = .running
        shell.select(threadID: UUID())
        #expect(shell.selectedTab == .chats)
        shell.selectedTab = .make
        shell.newChat()
        #expect(shell.selectedTab == .chats)
    }

    @Test func archivingTheOpenChatFromTheChannelsLeavesThemOpen() {
        let shell = ShellModel()
        let id = UUID()
        shell.select(threadID: id)
        shell.isPanelOpen = true
        shell.threadArchived(id)
        #expect(shell.selectedThreadID == nil && shell.isPanelOpen)
    }

    // MARK: - Everything

    @Test func everythingIsAChatWithARowOfItsOwn() {
        let shell = ShellModel()
        shell.selectedTab = .tasks
        shell.openEverything()
        #expect(shell.isEverythingOpen && shell.selectedTab == .chats)
        #expect(shell.sidebarItem == .chat(shell.everythingID))
        shell.newChat()
        #expect(!shell.isEverythingOpen)
    }

    /// Its chat can be archived or deleted like any other, and Everything is still there, empty.
    @Test(arguments: [true, false])
    func everythingStartsAgainWhenItsChatGoes(isDeleted: Bool) {
        let shell = ShellModel()
        let old = shell.everythingID
        shell.openEverything()
        if isDeleted { shell.threadDeleted(UUID()) } else { shell.threadArchived(UUID()) }
        #expect(shell.everythingID == old && shell.isEverythingOpen)
        if isDeleted { shell.threadDeleted(old) } else { shell.threadArchived(old) }
        #expect(shell.everythingID != old && shell.selectedThreadID == nil)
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
        let shell = ShellModel()
        shell.isCompact = true
        shell.selectedTab = .make
        shell.chooseModel()
        #expect(!shell.isModelPickerPresented, "the picker hangs on the chat")
        let asked = shell.takeChooseModelRequest()
        #expect(asked && shell.selectedTab == .chats)
        shell.isPanelOpen = true
        shell.chooseModel()
        #expect(shell.isModelPickerPresented && !shell.isPanelOpen)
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

    @Test(arguments: [(.bots, .chats), (.tasks, .tasks), (.running, .running), (.apps, .chats), (.artifacts, .make)] as [(PadArea, RootTab)])
    func aWindowThatGetsNarrowKeepsItsArea(area: PadArea, tab: RootTab) {
        let shell = ShellModel()
        shell.pick(.area(area))
        shell.layoutChanged(isRegular: false)
        #expect(shell.selectedTab == tab && shell.padArea == nil)
        if area == .bots { #expect(shell.isAgentsPresented) }
        if area == .apps { #expect(shell.isAppsPresented) }
        shell.layoutChanged(isRegular: true)
        #expect(shell.padArea == area && shell.selectedTab == .chats)
    }

    @Test func settingsStaysASheetAcrossLayouts() {
        let shell = ShellModel()
        shell.presentSettings()
        shell.layoutChanged(isRegular: false)
        #expect(shell.isSettingsPresented)
        shell.layoutChanged(isRegular: true)
        #expect(shell.isSettingsPresented && shell.padArea == nil)
    }

    /// One stack shows the chat and every area. The pages it reports while the areas change places are not the new one's.
    @Test func eachAreaHasPagesOfItsOwn() {
        let shell = ShellModel()
        let artifact = ArtifactListItem(origin: .local(UUID()), title: "Plan", kind: .page, updatedAt: .now, visibility: nil)
        let pages: [(PadArea, DetailRoute)] = [
            (.bots, .bots(.agent("a"))), (.tasks, .task("t")), (.apps, .apps(.extract)), (.artifacts, .artifact(artifact)),
        ]
        for (area, page) in pages {
            shell.pick(.area(area))
            #expect(shell.detailPath.isEmpty, "an area starts on its first page")
            shell.detailPath = [page]
            #expect(shell.detailPath == [page])
            shell.select(threadID: UUID())
            #expect(shell.detailPath.isEmpty, "nothing covers a picked chat")
            shell.detailPath = [page]
            #expect(shell.detailPath.isEmpty)
        }
        #expect(shell.agentPath.isEmpty && shell.taskPath.isEmpty, "the next pick starts those areas again")
        #expect(shell.openApps.path == [.extract] && shell.artifactPath == [artifact], "neither a picked chat nor its writes clear a page")
        shell.pick(.area(.tasks))
        shell.detailPath = [.bots(.agent("b")), .apps(.paper), .artifact(artifact)]
        #expect(shell.detailPath.isEmpty && shell.openApps.path == [.extract], "pages that are left over from another area")
        shell.pick(.area(.running))
        shell.detailPath = [.task("t")]
        #expect(shell.detailPath.isEmpty)
    }

    @Test func anUprightOrSmallWindowIsNarrow() {
        #expect(PadLayoutLogic.isNarrow(CGSize(width: 1032, height: 1376)), "13-inch iPad upright")
        #expect(PadLayoutLogic.isNarrow(CGSize(width: 800, height: 700)), "a small Stage Manager window")
        #expect(!PadLayoutLogic.isNarrow(CGSize(width: 1133, height: 744)), "iPad mini on its side")
    }

    // MARK: - Bots

    @Test func botsIsASheetOnTheCompactRootAndTheirChatsAreNot() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.open(.apps)
        shell.openBotPage("a")
        #expect(shell.isAgentsPresented && !shell.isAppsPresented && shell.agentPath == [.agent("a")])
        shell.selectedTab = .running
        shell.select(threadID: UUID())
        #expect(shell.selectedTab == .chats && !shell.isAgentsPresented)
    }

    @Test func theBotsSheetStaysWhenTheWindowChanges() {
        let shell = ShellModel()
        shell.layoutChanged(isRegular: false)
        shell.openAgents([.agent("a")])
        shell.layoutChanged(isRegular: true)
        #expect(shell.padArea == .bots && !shell.isAgentsPresented && shell.agentPath == [.agent("a")])
        shell.openBotPage("b")
        shell.layoutChanged(isRegular: false)
        #expect(shell.isAgentsPresented && shell.agentPath == [.agent("b")])
        shell.select(threadID: UUID())
        shell.layoutChanged(isRegular: true)
        shell.openBotPage("a")
        #expect(shell.isAgentsPresented && shell.padArea == nil, "over its chat")
        shell.layoutChanged(isRegular: false)
        #expect(shell.isAgentsPresented)
    }

    @Test func aTaskOpensInItsTabOrBesideTheSidebar() {
        let phone = ShellModel()
        phone.isCompact = true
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
        #expect(titles == ["Chat", "Tasks", "Make", "Running"])
        #expect(RootTab.allCases.allSatisfy { !$0.systemImage.isEmpty })
    }
}

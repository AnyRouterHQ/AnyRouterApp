import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct ShellModelTests {
    @Test func newChatClearsSelectionAndClosesSidebarOnlyWhenAsked() {
        let shell = ShellModel()
        shell.select(threadID: UUID(), closeSidebar: false)
        shell.isSidebarOpen = true
        shell.newChat(closeSidebar: false)
        #expect(shell.selectedThreadID == nil)
        #expect(shell.isSidebarOpen)
        shell.newChat(closeSidebar: true)
        #expect(!shell.isSidebarOpen)
    }

    @Test func browseModelsWaitsUntilThePickerHasDismissed() {
        let shell = ShellModel()
        shell.isModelPickerPresented = true
        shell.browseModels()
        #expect(shell.openHubAfterPicker)
        #expect(!shell.isHubPresented)
        shell.isModelPickerPresented = false
        shell.openHubAfterPickerDismissed()
        #expect(shell.isHubPresented)
        #expect(!shell.openHubAfterPicker)
    }

    @Test func dismissingThePickerWithoutBrowseLeavesTheHubClosed() {
        let shell = ShellModel()
        shell.openHubAfterPickerDismissed()
        #expect(!shell.isHubPresented)
    }

    @Test func hubIsASheetAndPickingAThreadDismissesIt() {
        let shell = ShellModel()
        shell.open(.hub, closeSidebar: false)
        #expect(shell.isHubPresented)
        let id = UUID()
        shell.select(threadID: id, closeSidebar: true)
        #expect(!shell.isHubPresented)
        #expect(shell.selectedThreadID == id)
    }

    @Test func appsIsASheetThatReplacesTheHubAndIsDismissedByPickingAThread() {
        let shell = ShellModel()
        shell.isSidebarOpen = true
        shell.open(.apps, closeSidebar: true)
        #expect(shell.isAppsPresented && !shell.isHubPresented && !shell.isSidebarOpen)
        shell.open(.hub, closeSidebar: false)
        #expect(shell.isHubPresented && !shell.isAppsPresented)
        shell.open(.apps, closeSidebar: false)
        shell.select(threadID: UUID(), closeSidebar: false)
        #expect(!shell.isAppsPresented)
        shell.open(.apps, closeSidebar: false)
        shell.newChat(closeSidebar: false)
        #expect(!shell.isAppsPresented)
    }

    @Test func agentsIsASheetAndOpeningAnAgentsChatDismissesIt() {
        let shell = ShellModel()
        shell.open(.agents, closeSidebar: false)
        #expect(shell.isAgentsPresented)
        let chat = UUID()
        shell.select(threadID: chat, closeSidebar: true)
        #expect(!shell.isAgentsPresented)
        #expect(shell.selectedThreadID == chat)
        shell.open(.agents, closeSidebar: false)
        shell.open(.apps, closeSidebar: false)
        #expect(!shell.isAgentsPresented && shell.isAppsPresented)
        shell.isAgentsPresented = true
        shell.isAgentsPresented = false
        #expect(shell.routeSheet == nil)
    }

    @Test func artifactsIsASheetThatReplacesAppsAndIsDismissedByPickingAThread() {
        let shell = ShellModel()
        shell.isSidebarOpen = true
        shell.open(.apps, closeSidebar: false)
        shell.open(.artifacts, closeSidebar: true)
        #expect(shell.isArtifactsPresented && !shell.isAppsPresented && !shell.isSidebarOpen)
        shell.select(threadID: UUID(), closeSidebar: false)
        #expect(!shell.isArtifactsPresented)
        shell.open(.artifacts, closeSidebar: false)
        shell.newChat(closeSidebar: false)
        #expect(!shell.isArtifactsPresented)
        shell.open(.artifacts, closeSidebar: false)
        shell.useTheApp()
        #expect(!shell.isArtifactsPresented)
    }

    @Test func readTextOpensPaperWithItsPhotosOnceAndEveryOtherPlaceClosesIt() {
        let shell = ShellModel()
        shell.isSidebarOpen = true
        shell.presentPaper(images: [Data([1]), Data([2])])
        #expect(shell.isPaperPresented && !shell.isSidebarOpen && !shell.isAppsPresented)
        #expect(shell.takePaperSeed() == [Data([1]), Data([2])])
        #expect(shell.takePaperSeed().isEmpty)

        shell.open(.apps, closeSidebar: false)
        #expect(!shell.isPaperPresented && shell.isAppsPresented)
        shell.presentPaper(images: [])
        shell.newChat(closeSidebar: false)
        #expect(!shell.isPaperPresented)
        shell.presentPaper(images: [])
        shell.select(threadID: UUID(), closeSidebar: false)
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

    @Test func toggleSidebarCommandBumpsTheRequestWithoutTouchingTheDrawerState() {
        let shell = ShellModel()
        let before = shell.sidebarToggleRequest
        shell.requestSidebarToggle()
        shell.requestSidebarToggle()
        #expect(shell.sidebarToggleRequest == before + 2)
        #expect(!shell.isSidebarOpen)
    }

    @Test func findCommandPresentsTheSearchScreen() {
        let shell = ShellModel()
        shell.presentSearch()
        #expect(shell.isSearchPresented)
    }

    @Test func openingAThreadFromSearchClosesTheSearchAndTheDrawer() {
        let shell = ShellModel()
        let id = UUID()
        shell.isSidebarOpen = true
        shell.presentSearch()
        shell.openFromSearch(threadID: id)
        #expect(shell.selectedThreadID == id)
        #expect(!shell.isSearchPresented)
        #expect(!shell.isSidebarOpen)
    }

    @Test func eachRouteSheetFlagReadsAndWritesTheOneSheetThatIsUp() {
        let shell = ShellModel()
        shell.isHubPresented = true
        shell.isAppsPresented = true
        #expect(shell.isAppsPresented && !shell.isHubPresented, "A second sheet replaces the first")
        shell.isHubPresented = false
        #expect(shell.isAppsPresented, "Closing a sheet that is not up leaves the one that is")
        shell.isExtractPresented = true
        shell.isArtifactsPresented = true
        shell.isPaperPresented = true
        #expect(shell.isPaperPresented && !shell.isExtractPresented && !shell.isArtifactsPresented && !shell.isAppsPresented)
        shell.isPaperPresented = false
        #expect(shell.routeSheet == nil)
        shell.open(.hub, closeSidebar: false)
        shell.open(.chat, closeSidebar: false)
        #expect(shell.routeSheet == nil)
    }

    @Test func settingsIsASheetNotARoute() {
        let shell = ShellModel()
        shell.isSidebarOpen = true
        shell.presentSettings(closeSidebar: true)
        #expect(shell.isSettingsPresented)
        #expect(!shell.isSidebarOpen)
        #expect(!shell.isHubPresented)
    }

    @Test func withASettingsTabSettingsOpensTheTabNotASheet() {
        let shell = ShellModel()
        shell.hasSettingsTab = true
        shell.presentSettings(closeSidebar: false, destination: .presets)
        #expect(shell.selectedTab == .settings)
        #expect(!shell.isSettingsPresented, "a sheet over the Settings tab would show Settings twice")
        #expect(shell.settingsDestination == .presets)
    }

    @Test func useTheAppClosesTheSheetsOverTheChat() {
        let shell = ShellModel()
        shell.isHubPresented = true
        shell.isSettingsPresented = true
        shell.isModelPickerPresented = true
        shell.useTheApp()
        #expect(!shell.isHubPresented)
        #expect(!shell.isSettingsPresented)
        #expect(!shell.isModelPickerPresented)
    }

    @Test func settingsCanOpenOnAPageAndAnotherOpenForgetsIt() {
        let shell = ShellModel()
        shell.presentSettings(closeSidebar: false, destination: .presets)
        #expect(shell.settingsDestination == .presets)
        shell.presentSettings(closeSidebar: false)
        #expect(shell.settingsDestination == nil, "Settings opened from the sidebar starts on its list")
    }

    @Test func deletingSelectedThreadResetsSelection() {
        let shell = ShellModel()
        let id = UUID()
        shell.select(threadID: id, closeSidebar: false)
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
        shell.select(threadID: UUID(), closeSidebar: false)
        #expect(shell.selectedTab == .chats && shell.isChatOpen)
        shell.selectedTab = .models
        shell.isChatOpen = false
        shell.newChat(closeSidebar: false)
        #expect(shell.selectedTab == .chats && shell.isChatOpen)
    }

    @Test func archivingTheOpenChatFromTheListLeavesTheListShown() {
        let shell = ShellModel()
        let id = UUID()
        shell.select(threadID: id, closeSidebar: false)
        shell.isChatOpen = false
        shell.threadArchived(id)
        #expect(shell.selectedThreadID == nil)
        #expect(!shell.isChatOpen)
    }

    @Test func everyTabHasATitleAndASymbol() {
        let titles = RootTab.allCases.map(\.title)
        #expect(titles == ["Chats", "Apps", "Models", "Settings"])
        #expect(RootTab.allCases.allSatisfy { !$0.systemImage.isEmpty })
    }
}

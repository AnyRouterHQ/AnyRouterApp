import Foundation
import Observation

@MainActor @Observable
final class ShellModel {
    enum Route: Hashable, Sendable { case chat, hub, agents, apps, extract, artifacts, paper }

    var selectedThreadID: UUID?
    /// The compact root's selected tab. Choosing a chat, a new chat or a share brings the Chats tab back.
    var selectedTab = RootTab.chats
    /// The Chats tab shows the chat (true) or the chat list (false). It starts on the chat, so a launch and a return after
    /// time away still open the restored or the fresh chat; Back goes to the list.
    var isChatOpen = true
    /// Archived chats stand on the chat list. A chat opened from there goes back to them.
    var isArchiveOpen = false
    /// The pages of the Bots tab, and of the Bots sheet in a regular-width window. A bot's chat is one of them, only in the
    /// tab. The chat screen shows `selectedThreadID`, so it is open in the Chats tab or here, never in both.
    var agentPath: [AgentRoute] = []
    /// The bot a chat belongs to, nil for a plain chat. The window sets it, because it has the store.
    @ObservationIgnored var agentOfChat: @MainActor (UUID) -> String? = { _ in nil }
    var isSidebarOpen = false
    var isSettingsPresented = false
    /// The compact root has a Settings tab, so Settings opens there. Only the regular-width iPad window shows it as a sheet.
    var hasSettingsTab = false
    /// The route sheet that is up. One value, so two route sheets can never be up together. Each `.sheet` in
    /// `AppShell` still binds its own Bool, derived from this.
    private(set) var routeSheet: Route?
    var isHubPresented: Bool {
        get { routeSheet == .hub }
        set { setRouteSheet(.hub, presented: newValue) }
    }
    var isAgentsPresented: Bool {
        get { routeSheet == .agents }
        set { setRouteSheet(.agents, presented: newValue) }
    }
    var isAppsPresented: Bool {
        get { routeSheet == .apps }
        set { setRouteSheet(.apps, presented: newValue) }
    }
    var isExtractPresented: Bool {
        get { routeSheet == .extract }
        set { setRouteSheet(.extract, presented: newValue) }
    }
    var isArtifactsPresented: Bool {
        get { routeSheet == .artifacts }
        set { setRouteSheet(.artifacts, presented: newValue) }
    }
    var isPaperPresented: Bool {
        get { routeSheet == .paper }
        set { setRouteSheet(.paper, presented: newValue) }
    }
    private(set) var paperSeed: [Data] = []
    private(set) var extractSeed: ExtractSeed?
    private(set) var decisionDraft: String?
    var isModelPickerPresented = false
    /// Browse models wants the hub. The hub opens from the picker's dismiss, not in the same turn: a second sheet
    /// started while the picker is still up is dropped, so the tap looks dead.
    var openHubAfterPicker = false
    var isSearchPresented = false
    var isReplyStreaming = false
    var didFocusComposerOnLaunch = false
    private(set) var sidebarToggleRequest = 0
    private(set) var inbound: InboundChat?
    /// A notification or a link that the user put off to go on editing.
    var heldVisit: Visit?

    var settingsDestination: SettingsDestination?

    func presentSettings(closeSidebar: Bool, destination: SettingsDestination? = nil) {
        settingsDestination = destination
        if hasSettingsTab { selectedTab = .settings } else { isSettingsPresented = true }
        if closeSidebar { isSidebarOpen = false }
    }

    init(selectedThreadID: UUID? = nil) {
        self.selectedThreadID = selectedThreadID
    }

    private func setRouteSheet(_ route: Route, presented: Bool) {
        if presented {
            routeSheet = route
        } else if routeSheet == route {
            routeSheet = nil
        }
    }

    func toggleSidebar() { isSidebarOpen.toggle() }

    func requestSidebarToggle() { sidebarToggleRequest += 1 }

    @discardableResult
    func returned(backgroundedAt: Date?, now: Date, delay: NewChatDelay) -> Bool {
        let decision = ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming)
        guard decision == .fresh else { return false }
        newChat(closeSidebar: true)
        return true
    }

    func launched(restoring threadID: UUID?, backgroundedAt: Date?, now: Date, delay: NewChatDelay) {
        let decision = ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming)
        selectedThreadID = decision == .resume ? selectedThreadID ?? threadID : nil
        if let id = selectedThreadID, let agentID = agentOfChat(id) { showBotChat(agentID) }
    }

    func newChat(closeSidebar: Bool) {
        selectedThreadID = nil
        isArchiveOpen = false
        showChat()
        routeSheet = nil
        if closeSidebar { isSidebarOpen = false }
    }

    func select(threadID: UUID, closeSidebar: Bool) {
        selectedThreadID = threadID
        if let agentID = agentOfChat(threadID) { showBotChat(agentID) } else { showChat() }
        routeSheet = nil
        if closeSidebar { isSidebarOpen = false }
    }

    func useTheApp() {
        routeSheet = nil
        isSettingsPresented = false
        isModelPickerPresented = false
        isSearchPresented = false
        openHubAfterPicker = false
    }

    /// Record the tap. A sheet calls `openHubAfterPickerDismissed` from `onDismiss`. The chat popover has no
    /// `onDismiss`, so it calls the same method on the next turn.
    func browseModels() {
        openHubAfterPicker = true
    }

    func openHubAfterPickerDismissed() {
        guard openHubAfterPicker else { return }
        openHubAfterPicker = false
        open(.hub, closeSidebar: true)
    }

    func open(_ route: Route, closeSidebar: Bool) {
        if route == .agents { openAgents([]) } else { routeSheet = route == .chat ? nil : route }
        if closeSidebar { isSidebarOpen = false }
    }

    /// Bots on one of its pages, with Back to the list. The compact root has a tab for it.
    func openAgents(_ path: [AgentRoute]) {
        agentPath = path
        if hasSettingsTab {
            selectedTab = .bots
            routeSheet = nil
        } else {
            routeSheet = .agents
        }
    }

    /// The page of the bot whose chat is open. In the tab it stands on the chat, so Back leads to the chat again; a chat
    /// that was opened from the page goes back to it.
    func openBotPage(_ agentID: String) {
        let page = AgentRoute.agent(agentID)
        openAgents(hasSettingsTab ? Array(agentPath.prefix(while: { $0 != page })) + [page] : [page])
    }

    /// The window took the other layout. Bots moves between its tab and its sheet, and a bot's chat into the one chat
    /// that a regular-width window shows.
    func layoutChanged(isRegular: Bool) {
        guard hasSettingsTab == isRegular else { return }
        hasSettingsTab = !isRegular
        // The field of one layout would come up as the sheet of the other.
        isSearchPresented = false
        if isRegular {
            leaveBotChat()
        } else if routeSheet == .agents {
            routeSheet = nil
            selectedTab = .bots
        }
    }

    /// The keyboard command that toggles the sidebar flips between the chat and the list.
    func toggleChatAndList() {
        if selectedTab == .chats, isChatOpen {
            isChatOpen = false
        } else if selectedTab == .bots, agentPath.contains(where: \.isChat) {
            leaveBotChat()
        } else if let selectedThreadID {
            select(threadID: selectedThreadID, closeSidebar: false)
        } else {
            showChat()
        }
    }

    func decide(about text: String) {
        decisionDraft = text
        open(.apps, closeSidebar: false)
    }

    func takeDecisionDraft() -> String? {
        defer { decisionDraft = nil }
        return decisionDraft
    }

    /// The search field of the chat list, so the compact root goes to that list first. An iPad window shows a sheet.
    func presentSearch() {
        if hasSettingsTab {
            leaveBotChat()
            selectedTab = .chats
            isChatOpen = false
            isArchiveOpen = false
        }
        isSearchPresented = true
    }

    func presentExtract(seed: ExtractSeed?) {
        extractSeed = seed
        open(.extract, closeSidebar: true)
    }

    func takeExtractSeed() -> ExtractSeed? {
        defer { extractSeed = nil }
        return extractSeed
    }

    func presentPaper(images: [Data]) {
        paperSeed = images
        open(.paper, closeSidebar: true)
    }

    func takePaperSeed() -> [Data] {
        defer { paperSeed = [] }
        return paperSeed
    }

    func start(_ request: InboundChat) {
        newChat(closeSidebar: true)
        isSettingsPresented = false
        isSearchPresented = false
        isModelPickerPresented = false
        inbound = request
    }

    func takeInbound() -> InboundChat? {
        defer { inbound = nil }
        return inbound
    }

    func openFromSearch(threadID: UUID) {
        select(threadID: threadID, closeSidebar: true)
        isSearchPresented = false
    }

    /// Archiving the open chat from the list must not push a new chat over that list.
    func threadArchived(_ id: UUID) {
        guard selectedThreadID == id else { return }
        let wasOpen = isChatOpen
        newChat(closeSidebar: false)
        isChatOpen = wasOpen
    }

    private func showChat() {
        leaveBotChat()
        selectedTab = .chats
        isChatOpen = true
    }

    private func leaveBotChat() {
        agentPath.removeAll(where: \.isChat)
    }

    /// The chat of a bot stands in the Bots tab. Back goes to the page of that bot it was opened from, else to the list.
    private func showBotChat(_ agentID: String) {
        guard hasSettingsTab else { return showChat() }
        isChatOpen = false
        selectedTab = .bots
        if let index = agentPath.firstIndex(of: .chat(agentID)) {
            agentPath.removeSubrange((index + 1)...)
        } else {
            leaveBotChat()
            agentPath = agentPath.filter { $0.agentID == agentID } + [.chat(agentID)]
        }
    }

    func threadDeleted(_ id: UUID) {
        guard selectedThreadID == id else { return }
        selectedThreadID = nil
        leaveBotChat()
    }
}

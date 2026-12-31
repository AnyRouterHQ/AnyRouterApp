import Foundation
import Observation

@MainActor @Observable
final class ShellModel {
    enum Route: Hashable, Sendable { case chat, agents, apps, extract, artifacts, paper }

    var selectedThreadID: UUID?
    /// The area beside the sidebar of a regular-width window. Nil shows the chat, and a compact window keeps it nil.
    private(set) var padArea: PadArea?
    /// What is open in the Apps tab or area. It outlives the screen, which goes when the iPad shows a chat in its place.
    let openApps = OpenApps()
    /// The stack of Apps writes its path through here. Only the iPad area needs to keep it: a sheet has its own path.
    func setAppsPath(_ path: [AppsRoute]) {
        guard padArea == .apps else { return }
        openApps.path = path
    }
    /// Goes up with each pick, also of what is open already, so a sidebar that floats over the window can close.
    private(set) var pickCount = 0
    /// The compact root's selected tab. Choosing a chat, a new chat or a share brings the Chat tab back.
    var selectedTab = RootTab.chats
    /// The top-left menu of the compact root: channels, bots, apps and account.
    var isMenuPresented = false
    /// The Chats tab shows the chat (true) or the chat list (false). It starts on the chat, so a launch and a return after
    /// time away still open the restored or the fresh chat; Back goes to the list.
    var isChatOpen = true
    /// Archived chats stand on the chat list. A chat opened from there goes back to them.
    var isArchiveOpen = false
    /// The pages of the Bots tab. In a regular-width window, of Bots beside the sidebar or of the sheet over a chat.
    /// A bot's chat is one of them, only in the tab. The chat screen shows `selectedThreadID`, so it is open in the Chats tab or here, never in both.
    var agentPath: [AgentRoute] = []
    /// The task whose page is open in Tasks, by its id.
    var taskPath: [String] = []
    /// The bot a chat belongs to, nil for a plain chat. The window sets it, because it has the store.
    @ObservationIgnored var agentOfChat: @MainActor (UUID) -> String? = { _ in nil }
    /// Settings is a sheet on both layouts: the compact root opens it from its menu, iPad from its sidebar.
    var isSettingsPresented = false
    /// True for the compact root (iPhone, or an iPad window narrow enough to take its layout).
    var isCompact = false
    /// The route sheet that is up. One value, so two route sheets can never be up together. Each `.sheet` in
    /// `AppShell` still binds its own Bool, derived from this.
    private(set) var routeSheet: Route?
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
    @ObservationIgnored private var choosesModelOnAppear = false
    /// Browse models wants On-Device Models. It opens from the picker's dismiss, not in the same turn: a second sheet
    /// started while the picker is still up is dropped, so the tap looks dead.
    var openHubAfterPicker = false
    var isSearchPresented = false
    var isReplyStreaming = false
    var didFocusComposerOnLaunch = false
    private(set) var sidebarToggleRequest = 0
    private(set) var sidebarOpenRequest = 0
    private(set) var inbound: InboundChat?
    /// A notification or a link that the user put off to go on editing.
    var heldVisit: Visit?

    var settingsDestination: SettingsDestination?

    func presentSettings(destination: SettingsDestination? = nil) {
        settingsDestination = destination
        isMenuPresented = false
        isSettingsPresented = true
    }

    /// A second sheet started in the same turn as dismissing the menu sheet can be dropped.
    @discardableResult
    func closeMenuThen(_ work: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        isMenuPresented = false
        return Task { @MainActor in work() }
    }

    /// On-Device Models, in Settings. A sheet over the chat would cover it.
    func openModels() {
        routeSheet = nil
        presentSettings(destination: .localModels)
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

    func requestSidebarToggle() { sidebarToggleRequest += 1 }

    @discardableResult
    func returned(backgroundedAt: Date?, now: Date, delay: NewChatDelay) -> Bool {
        let decision = ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming)
        guard decision == .fresh else { return false }
        newChat()
        return true
    }

    func launched(restoring threadID: UUID?, backgroundedAt: Date?, now: Date, delay: NewChatDelay) {
        let decision = ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming)
        selectedThreadID = decision == .resume ? selectedThreadID ?? threadID : nil
        if let id = selectedThreadID, let agentID = agentOfChat(id) { showBotChat(agentID) }
    }

    func newChat() {
        selectedThreadID = nil
        isArchiveOpen = false
        isMenuPresented = false
        showChat()
        routeSheet = nil
    }

    func select(threadID: UUID) {
        selectedThreadID = threadID
        if let agentID = agentOfChat(threadID) {
            showBotChat(agentID)
        } else {
            showChat()
            routeSheet = nil
        }
    }

    func useTheApp() {
        routeSheet = nil
        isSettingsPresented = false
        isMenuPresented = false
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
        openModels()
    }

    /// The row of the sidebar that is highlighted.
    var sidebarItem: SidebarItem? { padArea.map(SidebarItem.area) ?? selectedThreadID.map(SidebarItem.chat) }

    /// A pick in the sidebar. An area starts on its first page.
    func pick(_ item: SidebarItem) {
        switch item {
        case .chat(let id):
            openFromSearch(threadID: id)
        case .area(let area):
            routeSheet = nil
            agentPath = []
            taskPath = []
            padArea = area
            pickCount += 1
        }
    }

    func open(_ route: Route) {
        isMenuPresented = false
        if route == .agents { openAgents([]) } else { routeSheet = route == .chat ? nil : route }
    }

    /// New Bot was picked from the quick list. Bots takes it when it shows and opens the form.
    private(set) var wantsNewBot = false

    func requestNewBot() {
        if isCompact { openAgents([]) } else { pick(.area(.bots)) }
        wantsNewBot = true
    }

    func takeNewBotRequest() -> Bool {
        defer { wantsNewBot = false }
        return wantsNewBot
    }

    /// Bots on one of its pages, with Back to the list. On both layouts Bots is a sheet; on iPad it can also stand
    /// beside the sidebar, in which case the page goes into that column.
    func openAgents(_ path: [AgentRoute]) {
        agentPath = path
        isMenuPresented = false
        if !isCompact, padArea == .bots {
            routeSheet = nil
        } else {
            routeSheet = .agents
        }
    }

    /// Its page has nothing left to show.
    func taskDeleted(_ id: String) { taskPath.removeAll { $0 == id } }

    /// The page of a task, with Back to the list of Tasks.
    func openTask(_ id: String) {
        taskPath = [id]
        routeSheet = nil
        if isCompact {
            selectedTab = .tasks
        } else {
            padArea = .tasks
            pickCount += 1
        }
    }

    /// The page of the bot whose chat is open. In the Bots sheet it stands on the chat, so Back leads to the chat again;
    /// a chat that was opened from the page goes back to it.
    func openBotPage(_ agentID: String) {
        let page = AgentRoute.agent(agentID)
        openAgents(Array(agentPath.prefix(while: { $0 != page })) + [page])
    }

    /// The window took the other layout, and what is open stays open: an area becomes a tab or a sheet, Settings stays a
    /// sheet, and a bot's chat a page of the Bots sheet or the one chat of a regular-width window.
    func layoutChanged(isRegular: Bool) {
        guard isCompact == isRegular else { return }
        isCompact = !isRegular
        // Each layout has a field of its own, and the text typed in one is not in the other.
        isSearchPresented = false
        if isRegular {
            let showsBotChat = isAgentsPresented && agentPath.contains(where: \.isChat)
            padArea = showsBotChat ? nil : PadArea(tab: selectedTab)
            if !showsBotChat, padArea == nil, routeSheet == .agents { padArea = .bots }
            if !showsBotChat, padArea == nil, routeSheet == .apps { padArea = .apps }
            routeSheet = nil
            selectedTab = .chats
            leaveBotChat()
        } else {
            showInTabs()
        }
    }

    private func showInTabs() {
        if routeSheet == .agents {
            // A bot's page or chat stays in the sheet it was in.
        } else if let padArea {
            selectedTab = padArea.tab
            switch padArea {
            case .bots: routeSheet = .agents
            case .apps: routeSheet = .apps
            case .tasks, .artifacts: break
            }
        } else if let selectedThreadID, let agentID = agentOfChat(selectedThreadID) {
            showBotChat(agentID)
        } else {
            isChatOpen = true
        }
        self.padArea = nil
    }

    /// The keyboard command that toggles the sidebar flips between the chat and the list.
    func toggleChatAndList() {
        if selectedTab == .chats, isChatOpen {
            isChatOpen = false
        } else if isAgentsPresented, agentPath.contains(where: \.isChat) {
            leaveBotChat()
            routeSheet = nil
        } else {
            showOpenChat()
        }
    }

    private var isChatShown: Bool {
        guard isCompact else { return padArea == nil }
        return (selectedTab == .chats && isChatOpen) || (isAgentsPresented && agentPath.last?.isChat == true)
    }

    /// The keyboard command that chooses a model. The picker hangs on the chat, so a chat that is not shown comes back
    /// first and presents the picker when it is on screen. Under a sheet there is nothing to hang it on.
    func chooseModel() {
        guard !isSettingsPresented,
              routeSheet == nil || (routeSheet == .agents && agentPath.last?.isChat == true) else { return }
        if isChatShown {
            isModelPickerPresented = true
        } else {
            choosesModelOnAppear = true
            showOpenChat()
        }
    }

    func takeChooseModelRequest() -> Bool {
        defer { choosesModelOnAppear = false }
        return choosesModelOnAppear
    }

    private func showOpenChat() {
        if let selectedThreadID {
            select(threadID: selectedThreadID)
        } else {
            showChat()
        }
    }

    func decide(about text: String) {
        decisionDraft = text
        open(.apps)
    }

    func takeDecisionDraft() -> String? {
        defer { decisionDraft = nil }
        return decisionDraft
    }

    /// The Search tab on the compact root, or the sidebar's search field on iPad.
    func presentSearch() {
        isArchiveOpen = false
        guard isCompact else {
            // The window presents the search once its sidebar is open: a field that is not on screen takes no focus.
            sidebarOpenRequest += 1
            return
        }
        leaveBotChat()
        routeSheet = nil
        isMenuPresented = false
        isChatOpen = false
        selectedTab = .search
        isSearchPresented = true
    }

    func presentExtract(seed: ExtractSeed?) {
        extractSeed = seed
        open(.extract)
    }

    func takeExtractSeed() -> ExtractSeed? {
        defer { extractSeed = nil }
        return extractSeed
    }

    func presentPaper(images: [Data]) {
        paperSeed = images
        open(.paper)
    }

    func takePaperSeed() -> [Data] {
        defer { paperSeed = [] }
        return paperSeed
    }

    func start(_ request: InboundChat) {
        newChat()
        isSettingsPresented = false
        isMenuPresented = false
        isSearchPresented = false
        isModelPickerPresented = false
        inbound = request
    }

    func takeInbound() -> InboundChat? {
        defer { inbound = nil }
        return inbound
    }

    func openFromSearch(threadID: UUID) {
        select(threadID: threadID)
        isSearchPresented = false
    }

    /// Archiving the open chat from the list must not push a new chat over that list.
    func threadArchived(_ id: UUID) {
        guard selectedThreadID == id else { return }
        let wasOpen = isChatOpen, area = padArea
        newChat()
        isChatOpen = wasOpen
        padArea = area
    }

    private func showChat() {
        leaveBotChat()
        padArea = nil
        pickCount += 1
        selectedTab = .chats
        isChatOpen = true
    }

    private func leaveBotChat() {
        agentPath.removeAll(where: \.isChat)
    }

    /// A bot's chat stands in the Bots sheet on the compact root, or in the main chat area on iPad. Back goes to the page
    /// of that bot it was opened from, else to the list. Presenting a sheet instead of switching tabs keeps a chat opened
    /// from search from landing on a blank page (TestFlight #117).
    private func showBotChat(_ agentID: String) {
        let page = AgentRoute.chat(agentID)
        if isCompact {
            isChatOpen = false
            isMenuPresented = false
            routeSheet = .agents
        } else {
            padArea = nil
            isChatOpen = false
            selectedTab = .chats
        }
        if let index = agentPath.firstIndex(of: page) {
            agentPath.removeSubrange((index + 1)...)
        } else {
            leaveBotChat()
            agentPath = agentPath.filter { $0.agentID == agentID } + [page]
        }
    }

    func threadDeleted(_ id: UUID) {
        guard selectedThreadID == id else { return }
        selectedThreadID = nil
        leaveBotChat()
    }
}

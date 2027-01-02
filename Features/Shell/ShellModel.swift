import Foundation
import Observation

@MainActor @Observable
final class ShellModel {
    enum Route: Hashable, Sendable { case chat, agents, apps, extract, artifacts, paper }

    var selectedThreadID: UUID?
    /// The area beside the sidebar of a regular-width window. Nil shows the chat, and a compact window keeps it nil.
    private(set) var padArea: PadArea?
    /// What is open in the Apps area. It outlives the area, which goes when a chat is picked. The Apps sheet has its own.
    let openApps = OpenApps()
    /// The artifact whose page is open in Make.
    var artifactPath: [ArtifactListItem] = []

    /// The pages of the detail column, which has one stack for the chat and every area. A stack that leaves the column hands
    /// its pages to the next one there, and they stood blank over the chat. Here an area can only read and write pages of its own.
    var detailPath: [DetailRoute] {
        get {
            switch padArea {
            case .bots: agentPath.map(DetailRoute.bots)
            case .tasks: taskPath.map(DetailRoute.task)
            case .apps: openApps.path.map(DetailRoute.apps)
            case .artifacts: artifactPath.map(DetailRoute.artifact)
            case .running, nil: []
            }
        }
        set {
            switch padArea {
            case .bots: agentPath = newValue.compactMap(\.agentRoute)
            case .tasks: taskPath = newValue.compactMap(\.taskID)
            case .apps: openApps.path = newValue.compactMap(\.appsRoute)
            case .artifacts: artifactPath = newValue.compactMap(\.artifactItem)
            case .running, nil: break
            }
        }
    }
    /// Goes up with each pick, also of what is open already, so a sidebar that floats over the window can close.
    private(set) var pickCount = 0
    /// The compact root's selected tab. Choosing a chat, a new chat or a share brings the Chat tab back.
    var selectedTab = RootTab.chats
    /// The channels panel of the compact root, which moves the screen aside.
    var isPanelOpen = false {
        didSet {
            // A search that waits in a closed panel would be there again on the next look at the channels.
            if oldValue, !isPanelOpen { isSearchPresented = false }
        }
    }
    /// The chat that is always there, first in the list of channels. It is a chat like any other, whose id is known before
    /// its first message. The window keeps the id in the settings.
    var everythingID = UUID()
    var isEverythingOpen: Bool { selectedThreadID == everythingID }
    /// Archived chats stand on the list of chats, and it is still there when the list is opened again.
    var isArchiveOpen = false
    /// The pages of Bots, beside the sidebar or in its sheet.
    var agentPath: [AgentRoute] = []
    /// The task whose page is open in Tasks, by its id.
    var taskPath: [String] = []
    /// Settings is a sheet on both layouts, opened from the foot of the channels panel or the sidebar.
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
        isPanelOpen = false
        isSettingsPresented = true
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

    /// `isCovered` is true while a sheet is open: what is written in it belongs to the chat behind it, so that one stays.
    @discardableResult
    func returned(backgroundedAt: Date?, now: Date, delay: NewChatDelay, isCovered: Bool = false) -> Bool {
        switch ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming) {
        case .everything where !isCovered: openEverything()
        case .resume, .everything: return false
        case .fresh: newChat()
        }
        return true
    }

    func launched(restoring threadID: UUID?, backgroundedAt: Date?, now: Date, delay: NewChatDelay) {
        switch ResumeLogic.decide(backgroundedAt: backgroundedAt, now: now, delay: delay, isStreaming: isReplyStreaming) {
        case .resume: selectedThreadID = selectedThreadID ?? threadID ?? everythingID
        case .everything: selectedThreadID = everythingID
        case .fresh: selectedThreadID = nil
        }
    }

    func openEverything() {
        isArchiveOpen = false
        select(threadID: everythingID)
    }

    func newChat() {
        selectedThreadID = nil
        isArchiveOpen = false
        showChat()
        routeSheet = nil
    }

    func select(threadID: UUID) {
        selectedThreadID = threadID
        showChat()
        routeSheet = nil
    }

    func useTheApp() {
        routeSheet = nil
        isSettingsPresented = false
        isPanelOpen = false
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
            artifactPath = []
            padArea = area
            pickCount += 1
        }
    }

    func open(_ route: Route) {
        isPanelOpen = false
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
        isPanelOpen = false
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
        isPanelOpen = false
        if isCompact {
            selectedTab = .tasks
        } else {
            padArea = .tasks
            pickCount += 1
        }
    }

    /// The page of the bot whose chat is open, over that chat.
    func openBotPage(_ agentID: String) { openAgents([.agent(agentID)]) }

    /// The window took the other layout, and what is open stays open: an area becomes a tab or a sheet, and a tab or the
    /// sheet of an area becomes that area.
    func layoutChanged(isRegular: Bool) {
        guard isCompact == isRegular else { return }
        isCompact = !isRegular
        // Each layout has a field of its own, and the text typed in one is not in the other.
        isSearchPresented = false
        isPanelOpen = false
        if isRegular {
            padArea = PadArea(tab: selectedTab)
            if padArea == nil, routeSheet == .agents { padArea = .bots }
            if padArea == nil, routeSheet == .apps { padArea = .apps }
            routeSheet = nil
            selectedTab = .chats
        } else if let area = padArea {
            padArea = nil
            selectedTab = area.tab
            // A bot's page that is open over the area stays.
            guard routeSheet == nil else { return }
            switch area {
            case .bots: routeSheet = .agents
            case .apps: routeSheet = .apps
            case .tasks, .artifacts, .running: break
            }
        }
    }

    private var isChatShown: Bool { isCompact ? selectedTab == .chats : padArea == nil }

    /// The keyboard command that chooses a model. The picker hangs on the chat, so a chat that is not shown comes back
    /// first and presents the picker when it is on screen. Under a sheet there is nothing to hang it on.
    func chooseModel() {
        guard !isSettingsPresented, routeSheet == nil else { return }
        if isChatShown {
            isPanelOpen = false
            isModelPickerPresented = true
        } else {
            choosesModelOnAppear = true
            showChat()
        }
    }

    func takeChooseModelRequest() -> Bool {
        defer { choosesModelOnAppear = false }
        return choosesModelOnAppear
    }

    func decide(about text: String) {
        decisionDraft = text
        open(.apps)
    }

    func takeDecisionDraft() -> String? {
        defer { decisionDraft = nil }
        return decisionDraft
    }

    /// The search field is in the list of channels, which opens first: a field that is not on screen takes no focus.
    func presentSearch() {
        isArchiveOpen = false
        if isCompact { routeSheet = nil }
        sidebarOpenRequest += 1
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

    /// Archiving the open chat from the list must not close that list.
    func threadArchived(_ id: UUID) {
        renewEverything(after: id)
        guard selectedThreadID == id else { return }
        let (isListed, area) = (isPanelOpen, padArea)
        newChat()
        isPanelOpen = isListed
        padArea = area
    }

    func threadDeleted(_ id: UUID) {
        renewEverything(after: id)
        if selectedThreadID == id { selectedThreadID = nil }
    }

    /// The chat is gone or put away, so Everything starts again as an empty one.
    private func renewEverything(after id: UUID) {
        if id == everythingID { everythingID = UUID() }
    }

    private func showChat() {
        padArea = nil
        pickCount += 1
        selectedTab = .chats
        isPanelOpen = false
    }
}

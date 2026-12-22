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
    }

    func newChat(closeSidebar: Bool) {
        selectedThreadID = nil
        showChat()
        routeSheet = nil
        if closeSidebar { isSidebarOpen = false }
    }

    func select(threadID: UUID, closeSidebar: Bool) {
        selectedThreadID = threadID
        showChat()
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
        routeSheet = route == .chat ? nil : route
        if closeSidebar { isSidebarOpen = false }
    }

    func decide(about text: String) {
        decisionDraft = text
        open(.apps, closeSidebar: false)
    }

    func takeDecisionDraft() -> String? {
        defer { decisionDraft = nil }
        return decisionDraft
    }

    func presentSearch() { isSearchPresented = true }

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
        selectedTab = .chats
        isChatOpen = true
    }

    func threadDeleted(_ id: UUID) {
        if selectedThreadID == id { selectedThreadID = nil }
    }
}

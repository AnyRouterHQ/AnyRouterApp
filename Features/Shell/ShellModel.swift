import Foundation
import Observation

@MainActor @Observable
final class ShellModel {
    enum Route: Hashable, Sendable { case chat, hub, apps, extract, artifacts, paper }

    var selectedThreadID: UUID?
    var isSidebarOpen = false
    var isSettingsPresented = false
    var isHubPresented = false
    var isAppsPresented = false
    var isExtractPresented = false
    var isArtifactsPresented = false
    var isPaperPresented = false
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
        isSettingsPresented = true
        if closeSidebar { isSidebarOpen = false }
    }

    init(selectedThreadID: UUID? = nil) {
        self.selectedThreadID = selectedThreadID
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
        isHubPresented = false
        isAppsPresented = false
        isExtractPresented = false
        isArtifactsPresented = false
        isPaperPresented = false
        if closeSidebar { isSidebarOpen = false }
    }

    func select(threadID: UUID, closeSidebar: Bool) {
        selectedThreadID = threadID
        isHubPresented = false
        isAppsPresented = false
        isExtractPresented = false
        isArtifactsPresented = false
        isPaperPresented = false
        if closeSidebar { isSidebarOpen = false }
    }

    func useTheApp() {
        isHubPresented = false
        isSettingsPresented = false
        isAppsPresented = false
        isExtractPresented = false
        isArtifactsPresented = false
        isPaperPresented = false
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
        isHubPresented = route == .hub
        isAppsPresented = route == .apps
        isExtractPresented = route == .extract
        isArtifactsPresented = route == .artifacts
        isPaperPresented = route == .paper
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

    func threadArchived(_ id: UUID) {
        if selectedThreadID == id { newChat(closeSidebar: false) }
    }

    func threadDeleted(_ id: UUID) {
        if selectedThreadID == id { selectedThreadID = nil }
    }
}

import Foundation
import Observation
import SwiftData
import UIKit

@MainActor @Observable
final class ChatViewModel {
    enum Phase: Equatable { case idle, streaming, compacting }

    var input = ""
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String? { didSet { errorWantsModel = false } }
    /// Another model settles what `errorMessage` says.
    private(set) var errorWantsModel = false
    private(set) var offlineToolNote: String?
    private(set) var loadingModelName: String?
    private var ownThread: ThreadRecord?
    /// Nil in a new chat until its first send, and from the moment the chat is deleted: a screen that still has this view
    /// model then shows an empty chat and reads nothing of the deleted one.
    var thread: ThreadRecord? { isDiscarded ? nil : ownThread }
    /// The chat was deleted. Its reply ends, and nothing of it is saved or sent any more.
    var isDiscarded: Bool { ownThread.map { Self.isGone($0) } ?? false }
    private(set) var focusTick = 0
    private(set) var placeholder: Range<String.Index>?
    private(set) var placeholderPresetID: String?
    private(set) var voiceTick = 0
    /// The composer asks while this is set.
    var heldSend: HeldSend?
    private(set) var thinkingEnabled = false
    private(set) var toolsDisabled = false
    private(set) var memoryOff = false
    private(set) var chatInstructions: String?
    private(set) var preferredModelID: String?
    private(set) var pending: [ChatAttachment] = []
    private(set) var ingesting = 0
    @ObservationIgnored private var ingestTasks: [Task<Void, Never>] = []
    private(set) var failedAttachmentIDs: Set<UUID> = []
    /// The id that the thread of a new chat gets at its first send.
    let draftThreadID: UUID
    /// The chat's id from the start: a new chat has it before it has a thread, and a deleted one still has it.
    let id: UUID

    @ObservationIgnored var onThreadCreated: (@MainActor (UUID) -> Void)?
    /// Called when a reply with text ends, with that text, before a queued message starts the next reply. The end is an
    /// event, not a change of `isStreaming`: a queued send keeps it true from one reply to the next.
    @ObservationIgnored var onReplyEnded: (@MainActor (_ messageID: UUID, _ text: String) -> Void)?

    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let registry: ModelRegistry
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored let models: ModelStore
    @ObservationIgnored let save: (ModelContext) throws -> Void
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let toolHost: @MainActor (ToolContext) -> (any ToolHost)?
    /// The tools a request would list, to count them. `toolHost` is only asked for a reply.
    @ObservationIgnored let toolSpecs: @MainActor (ToolContext) -> [ToolSpec]
    @ObservationIgnored let isOnline: @MainActor () -> Bool
    @ObservationIgnored private let skipsToolsOffline: @MainActor (ToolContext) -> Bool
    @ObservationIgnored private let webSearch: PreSearcher
    @ObservationIgnored let attachmentStore: AttachmentStore
    /// Where the unsent message is kept. Nil for a chat that no screen shows.
    @ObservationIgnored let drafts: ChatDraftStore?
    @ObservationIgnored var savedDraft = ChatDraft()
    @ObservationIgnored var draftTask: Task<Void, Never>?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The chat screen turns this on: the first reply then asks for a short title, off the main path. Sends that no
    /// screen shows (shortcuts, tests) keep the first-message title.
    @ObservationIgnored var generatesTitles = false
    @ObservationIgnored private(set) var titleTask: Task<Void, Never>?
    @ObservationIgnored var promotedItem: QueueItem?
    @ObservationIgnored var isForeground = true
    @ObservationIgnored var sendsWhenActive = false
    @ObservationIgnored private var prewarmGate = PrewarmGate()
    @ObservationIgnored private var retriedAfterCompaction = false
    @ObservationIgnored var embedder: OnDeviceEmbedder?
    @ObservationIgnored var subagentsEnabled: @MainActor () -> Bool = { true }
    @ObservationIgnored var toolRouter: (@MainActor (String, [String]) async -> [String]?)?
    @ObservationIgnored var extractor: (any MemoryExtracting)?
    @ObservationIgnored private(set) var extractionTask: Task<Void, Never>?
    @ObservationIgnored private var run: AgentRunRecord?
    @ObservationIgnored let approver: (any ToolApproving)?
    /// The app's agents, so an agent's chat works with its memory, tools and limits, and its run follows the reply.
    @ObservationIgnored let agents: AgentStore?
    /// Set in the chat of a channel: its bots answer there, so this chat has no model and sends nothing to one itself.
    @ObservationIgnored let channel: ChannelChat?
    /// Nobody is there to answer: a call that has to ask first parks the reply, and its card shows when the chat opens.
    @ObservationIgnored var isUnattended = false
    /// A schedule started the run that writes here. Set before `send()`, which builds the reply's tools and notes before the run
    /// is stored.
    @ObservationIgnored var isScheduledRun = false
    @ObservationIgnored private(set) var isParked = false
    /// No screen shows the chat. Its reply goes on, but one that has to ask first waits until the chat is opened again.
    @ObservationIgnored private(set) var isAway = false
    @ObservationIgnored private var replySource: ModelSource?
    /// Connects those of the named tool sources that are servers and not connected. Nil when there is nothing to wait for.
    @ObservationIgnored private let connectTools: @MainActor (Set<String>) -> Task<Void, Never>?
    @ObservationIgnored private var toolWait: (replyID: UUID, task: Task<Void, Never>)?
    /// The call the user was asked about last.
    @ObservationIgnored var askedCallID: String?
    /// Lets the user change the app by asking in this chat. Only the chat screen gives it, so no other chat can.
    @ObservationIgnored let appControl: AppControlAccess?

    init(thread: ThreadRecord?, newChatID: UUID = UUID(), context: ModelContext, registry: ModelRegistry,
         settings: AppSettings, models: ModelStore,
         toolHost: @escaping @MainActor (ToolContext) -> (any ToolHost)? = { _ in nil },
         toolSpecs: @escaping @MainActor (ToolContext) -> [ToolSpec] = { _ in [] },
         approver: (any ToolApproving)? = nil,
         isOnline: @escaping @MainActor () -> Bool = { true },
         skipsToolsOffline: @escaping @MainActor (ToolContext) -> Bool = { _ in false },
         connectTools: @escaping @MainActor (Set<String>) -> Task<Void, Never>? = { _ in nil },
         webSearch: PreSearcher = .none,
         attachments: AttachmentStore = .shared,
         drafts: ChatDraftStore? = nil,
         agents: AgentStore? = nil,
         channel: ChannelChat? = nil,
         appControl: AppControlAccess? = nil,
         save: @escaping (ModelContext) throws -> Void = { try $0.save() },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.save = save
        self.now = now
        self.toolHost = toolHost
        self.toolSpecs = toolSpecs
        self.approver = approver.map { base in
            guard let id = thread?.agentID, let agents else { return base }
            return BotApprover(base: base) { agents.agent(id)?.name }
        }
        self.agents = agents
        self.channel = channel
        self.appControl = appControl
        self.isOnline = isOnline
        self.skipsToolsOffline = skipsToolsOffline
        self.connectTools = connectTools
        self.webSearch = webSearch
        self.attachmentStore = attachments
        self.drafts = drafts
        self.draftThreadID = newChatID
        self.id = thread?.id ?? newChatID
        self.ownThread = thread
        self.preferredModelID = thread?.modelID
        self.context = context
        self.registry = registry
        self.settings = settings
        self.models = models
        self.thinkingEnabled = thread?.thinkingEnabled ?? false
        self.toolsDisabled = thread?.toolsDisabled ?? false
        self.memoryOff = thread?.memoryOff ?? false
        self.chatInstructions = thread?.instructions
        if let draft = drafts?.draft(for: id) { restore(draft) }
        refreshContext()
        resumeWaitingRun()
    }

    var currentDraft: ChatDraft {
        ChatDraft(text: input, attachments: pending, mentions: mentions.compactMap { QueuedMention($0) },
                  presetSkill: presetSkill, isNewChat: thread == nil, origin: inputOrigin,
                  modelID: thread == nil ? preferredModelID : nil, authorship: input.isEmpty ? nil : inputAuthorship)
    }

    private func restore(_ draft: ChatDraft) {
        savedDraft = draft
        input = draft.text
        ownText = draft.text
        pending = draft.attachments.filter { attachmentStore.exists($0) }
        mentions = draft.mentions.map(\.item)
        presetSkill = draft.presetSkill
        inputOrigin = draft.origin
        if ownThread == nil { preferredModelID = draft.modelID }
        inputAuthorship = draft.text.isEmpty ? .typed : draft.authorship ?? .mixed
    }

    var supportsThinking: Bool { model?.supportsThinking ?? false }

    var supportsTools: Bool { model?.capabilities.contains(.tools) ?? false }

    var toolsEnabled: Bool { !toolsDisabled }

    func setToolsEnabled(_ on: Bool) {
        toolsDisabled = !on
        saveFlag { $0.toolsDisabled = !on }
        refreshContext()
    }

    func setMemoryOff(_ off: Bool) {
        memoryOff = off
        saveFlag { $0.memoryOff = off }
        refreshContext()
    }

    func setChatInstructions(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        chatInstructions = trimmed.isEmpty ? nil : trimmed
        saveFlag { $0.instructions = chatInstructions }
        refreshContext()
    }

    func setThinkingEnabled(_ on: Bool) {
        thinkingEnabled = on
        saveFlag { $0.thinkingEnabled = on }
    }

    /// The chat's own switches live on the view model for a draft chat too; a saved chat keeps them on its record.
    func saveFlag(_ write: (ThreadRecord) -> Void) {
        guard let thread else { return }
        write(thread)
        try? context.save()
    }

    var messages: [MessageRecord] {
        (thread?.messages ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    var isStreaming: Bool { phase == .streaming || channel?.isWorking == true }

    /// Something still goes on here that has to end before the chat may be dropped.
    var isBusy: Bool { phase != .idle || sendsWhenActive || ingesting > 0 }

    var isWritingInCloud: Bool { isStreaming && replySource == .anyrouter }

    var memoryActivity: Int { (isStreaming ? 1 : 0) | (loadingModelName == nil ? 2 : 0) }

    private var resolution: ModelStore.Resolution { models.resolve(preferred: preferredModelID) }

    var model: ModelDescriptor? { channel == nil ? resolution.model : nil }

    var modelNotice: String? {
        let resolution = resolution
        guard resolution.preferredUnavailable else { return nil }
        guard let fallback = resolution.model else { return "The model used earlier is unavailable. Choose another model." }
        return "The model used earlier is unavailable. Using \(fallback.shortName)."
    }

    /// How many times the person picked a model in this chat. The composer gives a selection tap on each pick, not when a
    /// thread opens with its own model.
    private(set) var modelChoiceCount = 0

    /// Changes the model of this chat only. The one for new chats is chosen in Settings (`ModelStore.select`).
    func choose(_ model: ModelDescriptor) {
        modelChoiceCount += 1
        preferredModelID = model.id
        models.telemetry.track(.modelSelected(source: model.source))
        refreshContext()
        guard let thread else { return draftChanged() }
        thread.modelID = model.id
        do {
            try save(context)
        } catch {
            errorMessage = "Could not save the chat: \(error.localizedDescription)"
        }
    }

    private(set) var isCompacting = false
    private(set) var compactionNote: String?

    var statusNote: String? { isCompacting ? String(localized: "Shortening the conversation…") : nil }

    var compactions: [Compaction] {
        guard let thread else { return [] }
        return thread.compactions
    }

    private var windowTokens: Int? { model.flatMap { CompactionLogic.window(for: $0) } }

    private func manualPlan() -> CompactionPlan? {
        guard let thread else { return nil }
        return CompactionLogic.plan(
            messages: thread.orderedMessages, compaction: thread.compactions.last, window: windowTokens,
            keepRecent: CompactionLogic.keepRecentManual)
    }

    var canCompact: Bool { phase == .idle && hasMessagesToFold }

    var hasMessagesToFold: Bool { model != nil && manualPlan() != nil }

    /// What fills the model's window. Kept, not computed: `refreshContext` works it out when a reply or a compaction ends,
    /// the chat opens, or the model or a switch of the chat changes, never per streamed token.
    var contextUse: ContextUse?
    /// The sheet with it is open (… › Context, or /context).
    var showsContext = false
    /// The next answer starts with a compaction (AC-24).
    var compactsNext = false

    @discardableResult
    func compactConversation(then goOn: @escaping @MainActor () -> Void = {}) -> Task<Void, Never>? {
        guard phase == .idle, let thread, let model = self.model, let plan = manualPlan() else { return nil }
        if isBlocked(model, for: .shorten) { return nil }
        phase = .compacting
        errorMessage = nil
        let task = Task { [weak self] in
            guard let self else { return }
            let folded = await self.fold(plan, model: model, thread: thread)
            if !folded, !Task.isCancelled { self.errorMessage = String(localized: "Could not shorten the conversation.") }
            self.phase = .idle
            self.task = nil
            goOn()
        }
        self.task = task
        return task
    }

    private func fold(_ plan: CompactionPlan, model: ModelDescriptor, thread: ThreadRecord) async -> Bool {
        isCompacting = true
        defer { isCompacting = false }
        guard let summary = await summarize(plan, model: model), !Self.isGone(thread) else { return false }
        var compaction = CompactionLogic.record(
            summary: summary, plan: plan, readOutside: OutsideText.isRead(by: plan, of: thread), now: Date())
        compaction.usedBefore = contextFraction
        let earlier = thread.compactions
        thread.compactions = earlier + [compaction]
        refreshContext()
        compaction.usedAfter = contextFraction
        thread.compactions = earlier + [compaction]
        // A failed save is reported by the save that ends the next reply; the summary stays in memory until then.
        try? save(context)
        return true
    }

    /// Drops the newest summary, so the model reads the messages under it again. They never left the chat.
    func undoCompaction() {
        guard phase == .idle, let thread, !thread.compactions.isEmpty else { return }
        thread.compactions.removeLast()
        try? save(context)
        refreshContext()
    }

    private func summarize(_ plan: CompactionPlan, model: ModelDescriptor) async -> String? {
        await CompactionLogic.summary(of: plan, by: registry.model(for: model), structured: model.source == .anyrouter)
    }

    /// The chat's request reached the model's trigger (agent v2 U18): what to fold first, so the reply has room. Nil without
    /// a known window. `placeholder` is the reply being written: it is in the thread already, empty, and is not part of the
    /// chat yet.
    func automaticPlan(
        thread: ThreadRecord, model: ModelDescriptor, used: Int, maxOutput: Int?, placeholder: UUID
    ) -> CompactionPlan? {
        guard let budget = ContextBudget.of(model, maxOutput: maxOutput), used >= budget.trigger else { return nil }
        return CompactionLogic.plan(
            messages: thread.orderedMessages.filter { $0.id != placeholder }, compaction: thread.compactions.last,
            window: budget.window, keepRecent: CompactionLogic.keepRecentAutomatic)
    }

    var canSend: Bool { phase == .idle && hasContent }

    var canQueue: Bool { isStreaming && hasContent }

    private var hasContent: Bool {
        ingesting == 0 && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty)
    }

    var attachmentNote: String? {
        AttachmentLogic.note(for: pending, model: model, alternative: AttachmentLogic.visionAlternative(in: models.models))
    }

    var visionAlternative: ModelDescriptor? {
        attachmentNote == nil ? nil : AttachmentLogic.visionAlternative(in: models.models)
    }

    func switchToVisionModel() {
        if let alternative = visionAlternative { choose(alternative) }
    }

    func attachImages(_ images: [(data: Data, filename: String)]) {
        add(images.count) { store, index in try await AttachmentIngest.image(from: images[index].data, filename: images[index].filename, store: store) }
    }

    func attachFiles(_ urls: [URL]) {
        add(urls.count) { store, index in try await AttachmentIngest.file(at: urls[index], store: store) }
    }

    func finishIngesting() async {
        let running = ingestTasks
        ingestTasks.removeAll()
        for task in running { await task.value }
    }

    private(set) var mentions: [MentionItem] = []

    var mentionableFiles: [ChatAttachment] {
        var seen = Set<UUID>()
        return (pending + messages.flatMap(\.attachments)).filter { seen.insert($0.id).inserted }
    }

    func addMention(_ item: MentionItem) {
        let cleaned = ComposerMention.removingQuery(from: input)
        if cleaned != input {
            input = cleaned
            ownText = cleaned
        }
        // One bot answers alone, so another one takes its place.
        if item.botID != nil { mentions = [] }
        if !mentions.contains(where: { $0.id == item.id }) { mentions.append(item) }
        draftChanged()
    }

    func removeMention(_ item: MentionItem) {
        mentions.removeAll { $0.id == item.id }
        draftChanged()
    }

    func choosePreset(_ preset: PromptPreset) {
        let cleaned = ComposerMention.removingQuery(from: input)
        if cleaned != input {
            input = cleaned
            ownText = cleaned
        }
        usePreset(preset)
    }

    func removePending(_ attachment: ChatAttachment) {
        guard pending.contains(where: { $0.id == attachment.id }) else { return }
        pending.removeAll { $0.id == attachment.id }
        failedAttachmentIDs.remove(attachment.id)
        attachmentStore.remove(attachment)
        saveDraft()
    }

    private func add(_ count: Int, _ read: @escaping @Sendable (AttachmentStore, Int) async throws -> ChatAttachment) {
        let room = max(0, AttachmentLogic.maxPerMessage - pending.count - ingesting)
        if count > room { errorMessage = "You can attach up to \(AttachmentLogic.maxPerMessage) files to a message." }
        let store = attachmentStore
        for index in 0..<min(count, room) {
            ingesting += 1
            ingestTasks.append(Task { [weak self] in
                do {
                    let attachment = try await read(store, index)
                    self?.finishIngest(.success(attachment))
                } catch {
                    self?.finishIngest(.failure(error))
                }
            })
        }
    }

    private func finishIngest(_ result: Result<ChatAttachment, Error>) {
        ingesting -= 1
        switch result {
        case .success(let attachment):
            pending.append(attachment)
            saveDraft()
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    var canRegenerate: Bool {
        guard phase == .idle, channel == nil, let last = messages.last else { return false }
        return last.role == .assistant || last.role == .user
    }

    func dismissError() { errorMessage = nil }

    func showError(_ message: String) { errorMessage = message }

    static func attachmentTitle(_ files: [ChatAttachment]) -> String {
        guard let first = files.first else { return "Attachment" }
        return first.filename
    }

    @discardableResult
    func send() -> Task<Void, Never>? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return nil }
        if let channel {
            ask(channel)
            return nil
        }
        guard let model = self.model else {
            errorMessage = "Choose a model first."
            errorWantsModel = true
            return nil
        }
        if isBlocked(model, for: .message) { return nil }
        // Files move first: if one cannot, nothing is sent and every file stays under the field.
        let threadID = thread?.id ?? draftThreadID
        guard let adopted = adoptPending(into: threadID) else { return nil }
        let thread = ensureThread(id: threadID, firstMessage: text.isEmpty ? Self.attachmentTitle(adopted) : text)
        models.telemetry.track(.messageSent(source: model.source))
        let user = MessageRecord(role: .user, content: text)
        context.insert(user)
        user.thread = thread
        user.attachments = adopted
        if nextSendFromClipboard { user.origin = MessageRecord.clipboardOrigin }
        nextSendFromClipboard = false
        if let inputOrigin { user.origin = inputOrigin }
        user.authorship = isUnattended ? .automatic : inputAuthorship
        pending = []
        input = ""
        inputOrigin = nil
        inputAuthorship = .typed
        let skill = presetSkill
        presetSkill = nil
        let named = mentions
        mentions = []
        saveDraft()
        retriedAfterCompaction = false
        let memory = MemoryStore(context: context).remember(text, messageID: user.id, thread: thread, source: model.source, settings: settings)
        guard toolRouter != nil else {
            return startStream(model: model, thread: thread, mentions: named, memory: memory, presetSkill: skill)
        }
        // Streaming from here, with the task where stop() reaches it: the router waits on the network before startStream.
        phase = .streaming
        let routing = Task { @MainActor in
            let routed = await self.routedToolNames(model: model, question: text)
            guard !Task.isCancelled else {
                self.phase = .idle
                self.task = nil
                self.queueReplyEnded(failure: nil)
                return
            }
            await self.startStream(
                model: model, thread: thread, mentions: named, memory: memory, presetSkill: skill, routedNames: routed
            ).value
        }
        task = routing
        return routing
    }

    /// The channel keeps the order itself, so a message can be sent while an earlier one is worked on.
    private func ask(_ channel: ChannelChat) {
        do {
            try channel.ask(input, mentions: mentions, origin: inputOrigin)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        errorMessage = nil
        (input, inputOrigin, inputAuthorship, mentions) = ("", nil, .typed, [])
        saveDraft()
    }

    @discardableResult
    func composerFocused() -> Task<Void, Never>? {
        let id = thread?.id ?? draftThreadID
        guard let model, prewarmGate.shouldPrewarm(model, chat: id) else { return nil }
        let chatModel = registry.model(for: model)
        return Task { await chatModel.prewarm(chat: id) }
    }

    func enqueue() {
        if let channel, canQueue { return ask(channel) }
        guard canQueue, let thread, let adopted = adoptPending(into: thread.id) else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = QueueItem(text: text, attachments: adopted, mentions: mentions.compactMap { QueuedMention($0) },
                             presetSkill: presetSkill, origin: inputOrigin, authorship: inputAuthorship)
        storeQueue(QueueLogic.enqueue(thread.queue, item))
        pending = []
        input = ""
        inputOrigin = nil
        inputAuthorship = .typed
        presetSkill = nil
        mentions = []
        saveDraft()
    }

    func storeQueue(_ queue: MessageQueue) {
        thread?.queue = queue
        try? save(context)
    }

    /// Sends a queued message as the next question. False when it cannot start (no model, offline): the caller keeps it.
    func sendQueued(_ item: QueueItem) -> Bool {
        guard let thread else { return false }
        guard let model else {
            errorMessage = "Choose a model first."
            errorWantsModel = true
            return false
        }
        if isBlocked(model, for: .queue) { return false }
        models.telemetry.track(.messageSent(source: model.source))
        let user = MessageRecord(role: .user, content: item.text)
        context.insert(user)
        user.thread = thread
        user.attachments = item.attachments
        user.origin = item.origin
        user.authorship = item.authorship
        retriedAfterCompaction = false
        let memory = MemoryStore(context: context).remember(item.text, messageID: user.id, thread: thread, source: model.source, settings: settings)
        _ = startStream(model: model, thread: thread, mentions: item.mentionItems, memory: memory, presetSkill: item.presetSkill)
        return true
    }

    var presetNeedingChoices: PromptPreset?

    var nextSendFromClipboard = false

    private(set) var pasteOffered = false
    private(set) var pastedBlock = ""
    /// The user types a "/" command. Words from the app, from another app or from a model never run one.
    private(set) var typesCommand = false
    /// Text the app put in the composer itself (a preset, a Shortcut). The change that brings exactly this text is not a paste.
    @ObservationIgnored private var ownText: String?
    /// `MessageRecord.choiceOrigin` while words that a model wrote are in the composer, also after they were edited. Only an
    /// emptied composer or another text drops it.
    @ObservationIgnored private var inputOrigin: String?
    /// Who wrote what is in the composer. Text from somewhere else counts until the composer is empty, also after edits.
    @ObservationIgnored var inputAuthorship = MessageAuthorship.typed

    /// The bundled skill the preset in the composer names. Its steps go with the next send, then it is gone; any other fill,
    /// or an emptied composer, drops it.
    @ObservationIgnored private var presetSkill: String?

    func armSkill(_ name: String?) { presetSkill = name }

    /// Puts words that a model wrote in the composer.
    func fillOffered(_ text: String) {
        fill(text)
        inputOrigin = MessageRecord.choiceOrigin
    }

    func fill(_ text: String) {
        // A preset trims the words that it goes around.
        if !text.contains(input.trimmingCharacters(in: .whitespacesAndNewlines)) {
            inputOrigin = nil
            inputAuthorship = .typed
        }
        presetSkill = nil
        input = text
        ownText = text
        pasteOffered = false
        placeholder = nil
        placeholderPresetID = nil
        focusTick += 1
    }

    /// Puts dictated words in the composer. They are never a command, also when they start with a slash.
    func dictate(_ text: String) {
        input = text
        ownText = text
    }

    var placeholderChoices: [String] {
        guard let blank = placeholder, let id = placeholderPresetID, blank.upperBound <= input.endIndex else { return [] }
        return ComposerPlaceholderChoices.choices(for: id, placeholder: String(input[blank]))
    }

    func fillPlaceholder(_ choice: String) {
        guard let blank = placeholder, blank.upperBound <= input.endIndex else { return }
        let step = ComposerPlaceholderChoices.fill(choice, in: input, replacing: blank)
        input = step.text
        ownText = step.text
        placeholder = step.next
        if step.next == nil { placeholderPresetID = nil }
        focusTick += 1
    }

    func inputChanged(from old: String, to new: String) {
        let own = ownText
        ownText = nil
        if new.isEmpty {
            presetSkill = nil
            inputOrigin = nil
            inputAuthorship = .typed
        }
        typesCommand = new != own && inputOrigin == nil && SlashLogic.isTyped(typesCommand, text: new)
        if new != own, MessageAuthorship.isPaste(from: old, to: new) { inputAuthorship = .mixed }
        let pasted = new == own ? nil : PasteOfferLogic.pastedText(from: old, to: new)
        pasteOffered = pasted != nil
        pastedBlock = pasted ?? ""
        draftChanged()
    }

    func applyToPaste(_ preset: PromptPreset) {
        if preset.hasOptions {
            pasteOffered = false
            presetNeedingChoices = preset
        } else {
            fill(PasteOfferLogic.apply(preset, to: input))
            armSkill(preset.skill)
        }
    }

    func usePreset(_ preset: PromptPreset) {
        if preset.hasOptions {
            presetNeedingChoices = preset
            return
        }
        fill(ComposerSuggestionLogic.prefill(preset.prompt, into: input))
        placeholder = ComposerSuggestionLogic.placeholderRange(in: input)
        placeholderPresetID = preset.id
        armSkill(preset.skill)
    }

    @discardableResult
    func finishChoices(_ preset: PromptPreset, selection: PresetSelection, message: String) -> Task<Void, Never>? {
        presetNeedingChoices = nil
        // The sheet starts with the words in the composer. An edit there does not make them the person's own.
        let origin = inputOrigin
        let authorship = MessageAuthorship.isPaste(from: input, to: message) ? .mixed : inputAuthorship
        fill(PresetOptionsLogic.composerText(preset, selection: selection, message: message))
        inputOrigin = origin
        inputAuthorship = authorship
        armSkill(preset.skill)
        return send()
    }

    @discardableResult
    func start(_ request: InboundChat, preset: PromptPreset?) -> Task<Void, Never>? {
        if !request.files.isEmpty { attachFiles(request.files) }
        let words = InboundChatLogic.composerText(preset: nil, text: request.text)
        if request.asksForText, let preset {
            fill(words)
            if !words.isEmpty { inputAuthorship = .mixed }
            presetNeedingChoices = preset
            return nil
        }
        let text = InboundChatLogic.composerText(preset: preset, text: request.text)
        // Only "open a new chat": what is written there stays.
        if text.isEmpty { focusTick += 1 } else { fill(text) }
        if !words.isEmpty { inputAuthorship = .mixed }
        armSkill(preset?.skill)
        if request.startsVoice { voiceTick += 1 }
        guard request.sendNow else { return nil }
        inputAuthorship = .automatic
        return send()
    }

    @discardableResult
    func sendNow(_ preset: PromptPreset) -> Task<Void, Never>? {
        guard phase == .idle else { return nil }
        input = preset.resolvedPrompt
        inputAuthorship = .typed
        armSkill(preset.skill)
        return send()
    }

    func stop() {
        if let channel { return channel.stop() }
        if let toolWait {
            toolWait.task.cancel()
            giveUpWaitingRun()
        } else {
            task?.cancel()
        }
    }

    /// No screen shows the chat any more. Its reply goes on; a call that waits for an answer keeps waiting, and so does one
    /// whose card is not back yet.
    func leave() {
        isAway = true
        saveDraft()
        if let toolWait {
            toolWait.task.cancel()
            endToolWait()
        } else if let run, !Self.isGone(run), run.status == .awaitingApproval {
            park()
        }
    }

    /// A screen shows the chat again, or for the first time.
    func comeBack() {
        isAway = false
        // The composer shows this chat's text in place of another's, which is not a paste.
        ownText = input
        resumeWaitingRun()
    }

    /// Stops the reply where it asks and keeps its run, so the chat goes on from there with the usual card.
    func park() {
        isParked = true
        stop()
    }

    /// Returns when the reply has ended, with the second try after a chat that was too long.
    func finishReplying() async {
        while let task { await task.value }
    }

    @discardableResult
    func regenerate() -> Task<Void, Never>? {
        guard canRegenerate, let thread, let model = self.model else { return nil }
        if isBlocked(model, for: .regenerate) { return nil }
        var memory: [MemoryUpdate] = []
        var made = AppControlTrace()
        var replaced: UUID?
        if let last = messages.last, last.role == .assistant {
            memory = last.memoryUpdates
            made = AppChangeLogic.kept(last.appControl)
            replaced = last.id
            try? agents?.dropFollowUp(plannedBy: last.id)
            remove(last)
        }
        guard messages.last?.role == .user else { return nil }
        let skill = SkillPickLogic.presetName(in: messages.last?.injectedContext)
        let task = startStream(model: model, thread: thread, memory: memory, presetSkill: skill, replacing: replaced, made: made)
        if let replaced, let run { agents?.replyReplaced(replaced, by: run.messageID) }
        return task
    }

    /// Says why no reply can start now. An agent's chat has one writer at a time, so its run and the user's messages do
    /// not mix.
    /// `held` is what waits when the person has to be asked first.
    private func isBlocked(_ model: ModelDescriptor, for held: HeldSend) -> Bool {
        if let accountBlock {
            errorMessage = accountBlock.localizedDescription
            return true
        }
        if let thread, thread.agentID != nil, thread.messages.contains(where: { LiveReplies.shared.ids.contains($0.id) }) {
            errorMessage = String(localized: "The bot is working in this chat. Wait until it is done, or stop its run.")
            return true
        }
        if !isOnline(), OfflineLogic.needsNetwork(model) {
            errorMessage = OfflineLogic.modelMessage(for: model, suggestion: OfflineLogic.suggestedModel(in: models.models))
            errorWantsModel = true
            return true
        }
        // Here and not only in the composer, so a reply again, the queue and a request from outside the app ask too.
        guard settings.consentNeeded(for: model) != nil else { return false }
        heldSend = held
        return true
    }

    /// The chat of an agent that may not work with the signed-in account: its memory and the credit belong to two people.
    private var accountBlock: AgentStoreError? { thread?.agentID.flatMap { agents?.accountBlock($0) } }

    /// Drops the message from the relationship first so `messages` is correct before the next save.
    private func remove(_ message: MessageRecord) {
        message.thread?.messages.removeAll { $0.id == message.id }
        context.delete(message)
    }

    /// Moves the pending files into the thread's folder. `nil` when one cannot move: it stays pending and
    /// marked, and an error says which file to remove or attach again. A file that is already gone is found
    /// before anything moves, so a failed send leaves the others where they were.
    private func adoptPending(into threadID: UUID) -> [ChatAttachment]? {
        var failed = pending.filter { !attachmentStore.exists($0) }
        var result = pending
        if failed.isEmpty {
            for index in result.indices {
                do {
                    result[index] = try attachmentStore.adopt(result[index], intoThread: threadID)
                } catch {
                    failed.append(result[index])
                }
            }
        }
        failedAttachmentIDs = Set(failed.map(\.id))
        guard failed.isEmpty else {
            pending = result
            errorMessage = "Could not send \(failed.map(\.filename).joined(separator: ", ")). Remove it and attach it again."
            return nil
        }
        return result
    }

    private func ensureThread(id: UUID, firstMessage: String) -> ThreadRecord {
        if let thread { return thread }
        let created = ThreadRecord(id: id, title: ThreadListLogic.title(fromFirstMessage: firstMessage))
        created.thinkingEnabled = thinkingEnabled
        created.toolsDisabled = toolsDisabled
        created.memoryOff = memoryOff
        created.instructions = chatInstructions
        created.titleSource = .firstMessage
        // Before the reply starts: a chat that is left while the tool router decides keeps the model picked for it.
        created.modelID = preferredModelID
        context.insert(created)
        ownThread = created
        onThreadCreated?(created.id)
        return created
    }

    static func toolContext(for thread: ThreadRecord, modelSource: ModelSource? = nil) -> ToolContext {
        let leftOut = Set(thread.leftOut)
        let all = thread.messages.flatMap { $0.attachments }.filter { !leftOut.contains(ContextUseLogic.key(of: $0)) }
        let user = thread.messages.filter { $0.role == .user }
        let own = user.filter { $0.origin != MessageRecord.choiceOrigin }.map(\.content)
        let offered = user.filter { $0.origin == MessageRecord.choiceOrigin }.map(\.content)
        let files = user.flatMap(\.attachments).filter { !leftOut.contains(ContextUseLogic.key(of: $0)) }.compactMap(\.extractedText)
        return ToolContext(attachments: all, userTexts: own + files, offeredTexts: offered, modelSource: modelSource,
                           botID: thread.agentID)
    }

    /// `memory` is what the user's message saved; its rows lead the reply. `resuming` is a run that waited for the user
    /// when the app closed: it goes on in its own reply instead of a new one.
    /// When several tools match, the decision-model sidecar may keep one or none. Nil keeps the word pick.
    private func routedToolNames(model: ModelDescriptor, question: String) async -> [String]? {
        guard model.source != .anyrouter, let router = toolRouter else { return nil }
        var probe = ToolContext()
        probe.modelSource = model.source
        probe.contextLength = model.contextLength
        probe.toolPick = .fresh(question: question)
        guard let host = toolHost(probe), host.specs.count >= 2 else { return nil }
        return await router(question, host.specs.map(\.name))
    }

    private func startStream(
        model: ModelDescriptor, thread: ThreadRecord, mentions: [MentionItem] = [], memory: [MemoryUpdate] = [],
        presetSkill: String? = nil, resuming: (reply: MessageRecord, run: AgentRunRecord)? = nil,
        routedNames: [String]? = nil, replacing: UUID? = nil, made: AppControlTrace = AppControlTrace()
    ) -> Task<Void, Never> {
        phase = .streaming
        replySource = model.source
        errorMessage = nil
        // A local model serves one request at a time: the title waits for a quieter moment (the next reply asks again).
        titleTask?.cancel()
        loadingModelName = (model.source == .gguf || model.source == .mlx) ? model.shortName : nil
        thread.modelID = model.id
        preferredModelID = model.id
        let assistant = resuming?.reply ?? MessageRecord(role: .assistant, content: "", modelName: model.shortName, modelID: model.id)
        if resuming == nil {
            assistant.toolsWereOn = toolsEnabled
        }
        // Read before the reply can be deleted with its chat: a deleted record must not be read.
        let replyID = assistant.id
        isParked = false
        LiveReplies.shared.begin(replyID) { [weak self] in self?.stop() }
        let agent = agents?.chatAgent(for: thread)
        // Nobody watches a run, so it gets no tool that changes something of the user's unasked.
        let isRun = isUnattended || agent?.work != nil || agents?.isRun(writing: replacing ?? replyID) == true
        // Only the user's own reply follows the Thinking switch.
        if resuming == nil, !isRun { assistant.thinkingWasOn = thinkingEnabled && model.supportsThinking }
        let recalled = memoryRecall(for: thread, model: model)
        let instructions = InstructionsLogic.effective(chat: chatInstructions, global: settings.systemPrompt)
        let profile = memoryProfile(for: thread, model: model)
        let recallBlock = MemoryRecallLogic.block(recalled)
        // A list of tools that the user chose for the agent is the whole list.
        let hasChosenTools = agent?.toolNames != nil
        let offered = offeredSkills(to: model, hasChosenTools: hasChosenTools)
        let skills = skillsNote(offered, for: model)
        let budget = PromptBudget.forModel(model)
        let presetSteps = SkillPickLogic.preset(presetSkill, budget: model.source == .anyrouter ? budget.skills : budget.skillSteps)
        let deviceSkill = presetSteps == nil && model.source != .anyrouter && toolsEnabled && mentions.isEmpty
            ? deviceSkillSteps(for: thread, model: model) : nil
        let question = Self.newestQuestion(in: thread)
        let givesTools = (toolsEnabled || !mentions.isEmpty) && model.capabilities.contains(.tools)
        if resuming == nil {
            let remembered = agent?.memoryBlock(
                for: model, besides: sentQuestions(in: thread, for: model, before: question, writing: replyID), isRun: isRun,
                isScheduled: isScheduledRun, hasTools: givesTools)
            question?.injectedContext = PromptAssembler.injectedContext(
                remembered, recallBlock, presetSteps ?? deviceSkill, ComposerMention.hint(for: mentions))
        }
        let prompt = ReplyStreamLogic.prompt(
            turns: turns(of: thread, for: model), excluding: replyID, compaction: thread.compactions.last,
            instructions: instructions, profile: profile, skills: skills)
        let history = prompt.messages
        context.insert(assistant)
        assistant.thread = thread
        let run = resuming?.run ?? AgentRunRecord(threadID: thread.id, messageID: replyID, modelID: model.id)
        context.insert(run)
        self.run = run
        if resuming == nil {
            assistant.memoryUpdates = memory
            assistant.appControl = made
            assistant.memoryHits = recalled.map { MemoryHit(memoryID: $0.candidate.id, text: $0.candidate.text) }
        }
        assistant.failure = ReplyFailure(kind: .interrupted, detail: String(localized: "The app closed while this reply was being written."))
        try? save(context)
        var generation = settings.generationParams
        generation.thinking = assistant.thinkingWasOn == true && model.supportsThinking
        let params = generation
        let system = prompt.systemPrompt
        let autoPlan = resuming == nil ? automaticPlan(thread: thread, model: model, used: prompt.total, maxOutput: params.maxTokens, placeholder: assistant.id) : nil
        compactionNote = nil
        var host: (any ToolHost)?
        /// Whether the chat has tools to look something up with. Those that change the app are no such tools.
        var hasTools = false
        let control = isRun ? nil : appControl(
            for: assistant, in: thread, model: model, question: question,
            skills: offered ?? (deviceSkill == nil ? [] : SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills())),
            isResuming: resuming != nil)
        let runID = run.id
        func recorded(_ base: any ToolHost, notes: ChatNotes? = nil) -> any ToolHost {
            let all = control.map { $0.host(over: base, approver: appControlApprover($0, run: run, reply: assistant), isSmall: model.source != .anyrouter) as any ToolHost } ?? base
            thread.toolSnapshot = ToolSnapshotLogic.extended(thread.toolSnapshot, with: all.specs.map(\.name))
            return RunRecordingHost(
                base: all, order: thread.toolSnapshot,
                round: { [weak self] text, calls in self?.noteRound(text, calls, runID: runID) },
                recite: { notes?.recitation },
                ended: { [weak self] rounds in self?.noteSent(rounds, replyID: replyID) })
        }
        offlineToolNote = nil
        let chatModel = registry.model(for: model).using(CloudCacheMiddleware(sessionID: thread.id))
        if givesTools {
            var toolContext = Self.toolContext(for: thread, modelSource: model.source)
            toolContext.contextLength = model.contextLength
            toolContext.forcedSourceIDs = ComposerMention.forcedSourceIDs(of: mentions)
            toolContext.onlyForced = !toolsEnabled
            toolContext.listsFileTools = model.source == .anyrouter
            toolContext.isOffline = !isOnline()
            let notes = model.source == .anyrouter && !hasChosenTools && !isRun ? ChatNotes(context: context, thread: thread) : nil
            toolContext.memoryTools = ownTools(
                for: model, thread: thread, reply: assistant, skills: offered, notes: notes, isRun: isRun, hasChosenTools: hasChosenTools,
                isTask: agent?.taskID != nil, isUsersTask: agent?.isUsersTask == true)
            if let agent {
                toolContext.toolNames = agent.toolNames
                toolContext.userTexts += agent.userTexts
                if isRun { toolContext.knowledge = { [weak self] in agent.knowledge(in: self?.thread) } }
            }
            toolContext.approver = approver.map { recordingApprover($0, run: run, reply: assistant) }
            let picksAgain = thread.toolPick.isEmpty || thread.toolPickCompactions != thread.compactions.count
            toolContext.toolPick = hasChosenTools ? nil : ReplyStreamLogic.toolPick(
                source: model.source, question: question?.content, picksAgain: picksAgain, routed: routedNames, kept: thread.toolPick)
            let mayDelegate = subagentsEnabled() && !hasChosenTools && !isRun
            let subagent = model.source == .anyrouter && toolsEnabled && mayDelegate ? subagentRunner(chatModel, thread: thread, runID: runID) : nil
            let offeredHost = toolHost(toolContext)
            let agentHost = agent?.host(
                over: offeredHost, model: chatModel, reply: assistant, approver: toolContext.approver,
                startsTasks: !isRun && question?.authorship != .automatic,
                isScheduled: isScheduledRun)
            host = (agentHost ?? offeredHost).map { base -> any ToolHost in
                hasTools = !base.specs.isEmpty
                if model.source != .anyrouter, picksAgain, !hasChosenTools, let offeredHost {
                    thread.toolPick = offeredHost.specs.map(\.name)
                    thread.toolPickCompactions = thread.compactions.count
                }
                return recorded(subagent.map { SubagentHost(base: base, runner: $0) as any ToolHost } ?? base, notes: notes)
            }
            if skipsToolsOffline(toolContext) { offlineToolNote = OfflineLogic.toolNote }
        }
        // The user can ask for a change of the app also while the tools of the chat are off.
        if host == nil, control != nil { host = recorded(AgentToolHost(builtIns: [], search: nil, mcp: nil)) }
        let tools = host?.specs.isEmpty == false ? host : nil
        var grounding: (query: String, context: ToolContext)?
        if toolsEnabled, resuming == nil, !hasTools, WebGrounding.appliesTo(model.source), webSearch.isOn(model.source),
            let question = thread.orderedMessages.last(where: { $0.role == .user })?.content,
            WebGrounding.needsFreshInfo(question) {
            var searchContext = Self.toolContext(for: thread, modelSource: model.source)
            searchContext.isOffline = !isOnline()
            if searchContext.isOffline {
                offlineToolNote = OfflineLogic.toolNote
            } else {
                grounding = (WebGrounding.query(from: question), searchContext)
            }
        }

        let telemetry = models.telemetry
        let source = model.source
        let started = ContinuousClock.now
        let startedAt = now()
        let clock = now
        let knownModels = models.models
        let groundingPlan = grounding
        let stops = agent?.stops
        let earlier = resuming?.run.state.usage
        let earlyStream = groundingPlan == nil && autoPlan == nil
            ? Self.opening(
                Agent(model: chatModel, prompt: ModelPrompt(system: system, messages: history), host: tools, settings: params, stops: stops),
                resuming: resuming?.run, reply: assistant)
            : nil
        // Strong on purpose: the chat screen drops the model after stop(), and finish/abandon must still run. They clear `task`.
        let task = Task {
            let stream: AsyncThrowingStream<ModelPart, Error>
            if let earlyStream {
                stream = earlyStream
            } else {
                if let plan = autoPlan, !(await self.fold(plan, model: model, thread: thread)) {
                    self.compactionNote = String(localized: "Could not shorten the conversation. It was sent as it is.")
                }
                if let plan = groundingPlan, !Self.isGone(assistant),
                    let results = await self.ground(query: plan.query, context: plan.context, assistant: assistant) {
                    question?.injectedContext = PromptAssembler.injectedContext(results, question?.injectedContext)
                    try? self.save(self.context)
                }
                // The chat was deleted while its summary was written or the web was searched.
                if Self.isGone(assistant) || Self.isGone(thread) { return self.abandon(replyID) }
                // The request as the chat is saved now. The system message stays as it was: a summary goes with the first
                // kept question.
                let sent = ReplyStreamLogic.prompt(
                    turns: self.turns(of: thread, for: model), excluding: assistant.id, compaction: thread.compactions.last,
                    instructions: instructions, profile: profile, skills: skills).messages
                stream = Agent(
                    model: chatModel, prompt: ModelPrompt(system: system, messages: sent), host: tools, settings: params, stops: stops
                ).run()
            }
            var failure: ReplyFailure?
            var firstTokenSeen = false
            var reported: ResponseMetadata?
            var tokens: Usage?
            var ttftMs: Int?
            // A fast local model makes 50 tokens a second, in bursts; the reply shows them at a steady pace (TextPacer).
            let pending = PacedText(smooth: !UIAccessibility.isReduceMotionEnabled, clock: clock) { piece in
                if !Self.isGone(assistant), !Self.isGone(thread) { assistant.content += piece }
            }
            pending.start()
            defer { pending.stop() }
            var splitter = ReasoningSplitter()
            // The last round's text as the model generated it, which a local model reads again next turn (agent v2 K3b4).
            var written = ""
            var finishReason: String?
            var thoughts = ReasoningRecorder()
            // Set by a tool call: what the reply writes next is a new paragraph.
            var isNewRound = false
            var thoughtsShownAt: TimeInterval?
            @MainActor func showThoughts(_ piece: String) {
                thoughts.add(piece, at: clock())
                let time = clock()
                if let last = thoughtsShownAt, time - last < Self.textInterval { return }
                thoughtsShownAt = time
                assistant.reasoning = thoughts.trace
            }
            @MainActor func endThoughts() {
                guard !thoughts.hasEnded, thoughts.trace != nil else { return }
                thoughts.end(at: clock())
                assistant.reasoning = thoughts.trace
            }
            /// Shows what the splitter still held.
            @MainActor func show(_ rest: ReasoningSplitter.Output) {
                if !rest.reasoning.isEmpty { showThoughts(rest.reasoning) }
                if !rest.text.isEmpty { pending.add(rest.text) }
            }
            var checkpoint = AgentRunLogic.Checkpoint(node: .generate, round: run.round)
            var toolStarts: [String: TimeInterval] = [:]
            var toolMs = 0
            @MainActor func metadata() -> ResponseMetadata {
                Self.finalMetadata(
                    reported, tokens: tokens, earlier: earlier, model: model, ttftMs: ttftMs,
                    totalMs: Self.milliseconds(clock() - startedAt), toolMs: toolMs,
                    toolCostUSD: assistant.toolSteps.compactMap { $0.result?.costUSD }.reduce(0, +),
                    toolTokens: SubagentLogic.spentTokens(assistant.toolSteps),
                    nameOf: { id in knownModels.first { $0.wireID == id }?.displayName })
            }
            do {
                for try await delta in stream {
                    if Task.isCancelled, !self.keepsWhileParked(delta) { continue }
                    if Self.isGone(assistant) || Self.isGone(thread) { break }
                    if case .text = delta {} else { pending.flush() }
                    switch delta {
                    case .reasoning(let piece):
                        self.modelHasLoaded()
                        showThoughts(piece)
                    case .text(let piece):
                        written += piece
                        let split = splitter.feed(piece)
                        if !split.reasoning.isEmpty {
                            self.modelHasLoaded()
                            showThoughts(split.reasoning)
                        }
                        if split.text.isEmpty { continue }
                        endThoughts()
                        let gap = isNewRound ? ReasoningLogic.gap(after: assistant.content) : ""
                        isNewRound = false
                        if !firstTokenSeen {
                            firstTokenSeen = true
                            self.loadingModelName = nil
                            ttftMs = Self.milliseconds(clock() - startedAt)
                            telemetry.track(.firstTokenMs(TelemetryEvent.milliseconds(ContinuousClock.now - started), source: source))
                        }
                        pending.add(gap + split.text)
                    case .toolCall(let call):
                        show(splitter.endRound())
                        pending.flush()
                        thoughts.endRound(at: clock())
                        if thoughts.trace != nil { assistant.reasoning = thoughts.trace }
                        isNewRound = true
                        written = ""
                        let step = ToolStep(call: call, result: nil, sourceID: tools?.sourceID(forTool: call.name))
                        assistant.toolSteps = AgentRunLogic.adding(step, to: assistant.toolSteps)
                        toolStarts[call.id] = clock()
                    case .toolResult(let result):
                        Self.fill(result, in: assistant)
                        if let start = toolStarts.removeValue(forKey: result.callID) { toolMs += Self.milliseconds(clock() - start) }
                    case .usage(let usage):
                        tokens = usage
                        run.state.usage = earlier.map { $0 + usage } ?? usage
                    case .metadata(let metadata): reported = metadata
                    case .finish(let reason): finishReason = reason
                    case .wrote: break
                    }
                    if let next = AgentRunLogic.checkpoint(after: delta, from: checkpoint) {
                        checkpoint = next
                        if run.status != .awaitingApproval { run.node = next.node }
                        run.round = next.round
                        run.updatedAt = Date()
                        try? self.save(self.context)
                    }
                }
            } catch is CancellationError {
            } catch {
                // Stop can also end the request with a URL error; only a reply the user did not stop has failed.
                if !Task.isCancelled {
                    failure = ReplyFailureLogic.classify(
                        error,
                        hasMemoryEntitlement: MemoryEntitlement.allowsLargeMapping(MemoryEntitlement.kernelEntitlementsForThisApp())
                    )
                }
            }
            if Self.isGone(assistant) || Self.isGone(thread) {
                self.abandon(replyID)
                return
            }
            show(splitter.finish())
            pending.flush()
            endThoughts()
            if thoughts.trace != nil { assistant.reasoning = thoughts.trace }
            if self.isParked {
                // The user may give the run up instead of answering, and then this is all that says what it cost.
                assistant.metadata = metadata()
                self.leaveWaiting(replyID)
                return
            }
            if failure == nil, params.thinking, !Task.isCancelled {
                failure = ReplyFailureLogic.thoughtTooLong(finishReason: finishReason, lastRound: written)
            }
            // A reply with thinking on goes back as its answer alone.
            if [.gguf, .mlx].contains(source), assistant.toolSteps.isEmpty, !params.thinking, !written.isEmpty {
                assistant.writtenText = written
            }
            if !assistant.content.isEmpty || !assistant.toolSteps.isEmpty || assistant.reasoning != nil {
                assistant.metadata = metadata()
            }
            telemetry.track(.usage(source: source, outputTokens: tokens?.output ?? 0))
            self.finish(assistant, in: thread, failure: failure)
        }
        self.task = task
        return task
    }

    /// The reply's stream: a new run, or one that goes on from where it stopped (agent design 1.3). The app's loop goes on
    /// from its saved rounds; Apple's framework loop cannot be entered again, so it goes on as a new turn.
    private static func opening(
        _ agent: Agent, resuming run: AgentRunRecord?, reply: MessageRecord
    ) -> AsyncThrowingStream<ModelPart, Error> {
        guard let run else { return agent.run() }
        let steps = reply.toolSteps
        if !agent.traits.runsTools, let resume = AgentRunLogic.resume(run.state, steps: steps) {
            return agent.run(resuming: resume)
        }
        return agent.continuing(
            text: reply.content, done: steps.compactMap(\.result), calls: steps.filter { $0.result == nil }.map(\.call))
    }

    /// After a launch the server of the tool that waits is not connected yet, and the call would answer "Unknown tool". Until it
    /// is, the chat is as busy as with the card on the screen, so what the user writes is queued behind the answer.
    func resumeWaitingRun() {
        guard !isAway, let waiting = waitingRun() else { return }
        let sources = Set(waiting.reply.toolSteps.filter { $0.result == nil }.compactMap(\.sourceID))
        guard isOnline(), let connecting = connectTools(sources) else {
            _ = startStream(model: waiting.model, thread: waiting.thread, resuming: (waiting.reply, waiting.run))
            return
        }
        phase = .streaming
        let replyID = waiting.reply.id
        LiveReplies.shared.begin(replyID) { [weak self] in self?.stop() }
        // Strong on purpose, as in `startStream`: the reply must not stay marked as live.
        toolWait = (replyID, Task {
            await connecting.value
            if !Task.isCancelled { self.goOnAfterToolWait() }
        })
    }

    private func goOnAfterToolWait() {
        endToolWait()
        if let waiting = waitingRun() {
            _ = startStream(model: waiting.model, thread: waiting.thread, resuming: (waiting.reply, waiting.run))
        } else {
            sendQueuedAfterToolWait()
        }
    }

    /// The run was given up meanwhile, so no reply ends that would send what is queued.
    private func sendQueuedAfterToolWait() {
        if let thread, !Self.isGone(thread) { queueReplyEnded(failure: nil) }
    }

    /// Stopped before its card is back, the reply ends as one that is stopped at the card: `finish` reads from its task that
    /// it was cancelled.
    private func giveUpWaitingRun() {
        endToolWait()
        guard let waiting = waitingRun() else { return sendQueuedAfterToolWait() }
        let replyID = waiting.reply.id
        phase = .streaming
        run = waiting.run
        task = Task {
            if Self.isGone(waiting.reply) || Self.isGone(waiting.thread) { return self.abandon(replyID) }
            self.finish(waiting.reply, in: waiting.thread, failure: nil)
        }
        task?.cancel()
    }

    private func endToolWait() {
        if let id = toolWait?.replyID { LiveReplies.shared.end(id) }
        toolWait = nil
        phase = .idle
    }

    private func waitingRun() -> (model: ModelDescriptor, thread: ThreadRecord, reply: MessageRecord, run: AgentRunRecord)? {
        guard phase == .idle, let thread, !Self.isGone(thread), accountBlock == nil,
            let run = (try? context.fetch(FetchDescriptor<AgentRunRecord>()))?
                .first(where: { $0.threadID == thread.id && $0.status == .awaitingApproval }),
            let reply = thread.messages.first(where: { $0.id == run.messageID }),
            !LiveReplies.shared.ids.contains(reply.id),
            let model = models.models.first(where: { $0.id == run.modelID })
        else { return nil }
        return (model, thread, reply, run)
    }

    func liveRun(_ id: UUID) -> AgentRunRecord? {
        guard let run, run.id == id, !isParked, !Self.isGone(run) else { return nil }
        return run
    }

    private func subagentRunner(_ model: any ChatModel, thread: ThreadRecord, runID: UUID) -> SubagentRunner? {
        guard model.traits.runsSubagents else { return nil }
        var toolContext = Self.toolContext(for: thread, modelSource: model.descriptor.source)
        toolContext.isOffline = !isOnline()
        toolContext.approver = approver.map { base in PresentApprover(base: base) { [weak self] in self?.isAway == true } }
        guard let tools = toolHost(toolContext).map({ SubagentToolHost(base: $0) }), SubagentLogic.canResearch(tools.specs) else { return nil }
        let params = settings.generationParams
        return SubagentRunner(
            model: model, settings: params, tools: tools,
            onSteps: { [weak self] call, steps in self?.noteSubagent(steps, of: call, runID: runID) })
    }

    /// `readsAll` also gives what the user took out of the context, to count it.
    func turns(of thread: ThreadRecord, for model: ModelDescriptor, readsAll: Bool = false) -> [ModelMessage] {
        let leftOut = readsAll ? [] : Set(thread.leftOut)
        var steps: [UUID: [ToolStep]] = [:]
        var sent: [UUID: [AgentRound]] = [:]
        var written: [UUID: String] = [:]
        for message in thread.messages {
            steps[message.id] = message.toolSteps
            if message.modelID == model.id {
                sent[message.id] = message.sentRounds
                written[message.id] = message.writtenText
            }
        }
        let scopes = MemoryStore(context: context).items.map { (id: $0.id, scope: $0.scope) }
        let memoryOn = settings.useMemory && !thread.memoryOff
        let contexts = PromptAssembler.replayed(thread.messages.sorted { $0.createdAt < $1.createdAt }, for: model.id) { reply in
            MemoryRecallLogic.mayResend(
                reply.memoryHits, scopes: scopes, memoryOn: memoryOn, toCloud: OfflineLogic.needsNetwork(model),
                deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats)
        }
        return ToolDigestLogic.turns(thread.orderedMessages, steps: steps, sent: sent).map { message -> ModelMessage in
            var turn = ContextUseLogic.leaving(leftOut, outOf: PromptAssembler.sent(message, context: contexts[message.id]))
            if turn.parts.allSatisfy(\.isText) { turn.written = written[message.id] }
            return turn
        }
    }

    /// The earlier questions as this model reads them again, with what was put in front of them.
    private func sentQuestions(
        in thread: ThreadRecord, for model: ModelDescriptor, before question: MessageRecord?, writing replyID: UUID
    ) -> [String] {
        let live = CompactionLogic.context(
            messages: turns(of: thread, for: model).filter { $0.id != replyID }, compaction: thread.compactions.last)
        return live.messages.filter { $0.role == .user && $0.id != question?.id }.map(\.content)
    }

    /// A deleted record (or one whose context is gone) must not be read or written: SwiftData traps on it.
    static func isGone(_ model: some PersistentModel) -> Bool {
        model.isDeleted || model.modelContext == nil
    }

    static func newestQuestion(in thread: ThreadRecord) -> MessageRecord? {
        thread.messages.filter { $0.role == .user }.max { $0.createdAt < $1.createdAt }
    }

    private func abandon(_ replyID: UUID) {
        LiveReplies.shared.end(replyID)
        endRun()
        phase = .idle
        task = nil
        loadingModelName = nil
        agents?.replyEnded(replyID, stopped: true)
    }

    /// The run record stays, waiting for the approval, and the reply keeps the marker of one that did not end.
    private func leaveWaiting(_ replyID: UUID) {
        LiveReplies.shared.end(replyID)
        run = nil
        phase = .idle
        task = nil
        loadingModelName = nil
        try? save(context)
        agents?.replyWaits(replyID)
        // The user came back before the reply had stopped.
        if !isAway, !isUnattended { resumeWaitingRun() }
    }

    private func endRun() {
        if let run, !Self.isGone(run) { context.delete(run) }
        run = nil
    }

    nonisolated static let textInterval: TimeInterval = 0.05

    static func milliseconds(_ seconds: TimeInterval) -> Int { max(0, Int((seconds * 1000).rounded())) }

    static func finalMetadata(
        _ reported: ResponseMetadata?, tokens: Usage?, earlier: Usage? = nil, model: ModelDescriptor,
        ttftMs: Int?, totalMs: Int, toolMs: Int = 0, toolCostUSD: Decimal = 0, toolTokens: (prompt: Int, completion: Int) = (0, 0),
        nameOf: (String) -> String?
    ) -> ResponseMetadata {
        var metadata = reported ?? ResponseMetadata()
        if model.source != .anyrouter {
            metadata.servedModelID = model.id
            metadata.servedModelName = model.shortName
            metadata.provider = OfflineLogic.needsNetwork(model) ? ApplePCCLogic.place : "On device"
            metadata.costUSD = 0
        } else {
            let served = metadata.servedModelID ?? model.wireID
            metadata.servedModelID = served
            metadata.servedModelName = served == model.wireID
                ? model.shortName : (nameOf(served) ?? ResponseFormat.prettyName(served))
        }
        if metadata.promptTokens == nil { metadata.promptTokens = tokens?.input }
        if metadata.completionTokens == nil { metadata.completionTokens = tokens?.output }
        if metadata.decodedTokens == nil { metadata.decodedTokens = tokens?.decoded }
        if metadata.cachedTokens == nil, let read = tokens?.cacheRead, read > 0 { metadata.cachedTokens = read }
        if metadata.cacheWriteTokens == nil, let written = tokens?.cacheWrite, written > 0 { metadata.cacheWriteTokens = written }
        if metadata.costUSD == nil { metadata.costUSD = tokens?.costUSD }
        if let earlier { metadata = metadata.adding(earlier) }
        metadata.ttftMs = ttftMs
        metadata.totalMs = totalMs
        if toolMs > 0 { metadata.toolMs = toolMs }
        if toolCostUSD > 0 { metadata.costUSD = (metadata.costUSD ?? 0) + toolCostUSD }
        return SubagentLogic.adding(toolTokens, to: metadata)
    }

    private func ground(query: String, context: ToolContext, assistant: MessageRecord) async -> String? {
        let call = ToolCall(
            id: UUID().uuidString, name: WebSearchBinding.name,
            argumentsJSON: JSONValue.object(["query": .string(query)]).jsonString())
        assistant.toolSteps.append(ToolStep(call: call, result: nil, sourceID: ToolSourceCatalog.anyRouter.id))
        let found = await webSearch.search(query, context)
        if Self.isGone(assistant) { return nil }
        guard let answer = found else {
            assistant.toolSteps.removeAll { $0.call.id == call.id }
            return nil
        }
        Self.fill(ToolResult(callID: call.id, name: call.name, text: answer.text, isError: answer.isError), in: assistant)
        return answer.isError ? nil : WebGrounding.context(for: WebGrounding.parse(answer.text))
    }

    /// Called for each piece of a thought. Setting the value again would redraw the message list each time.
    private func modelHasLoaded() {
        if loadingModelName != nil { loadingModelName = nil }
    }

    private static func fill(_ result: ToolResult, in assistant: MessageRecord) {
        var steps = assistant.toolSteps
        guard let index = steps.firstIndex(where: { $0.call.id == result.callID }) else { return }
        steps[index].result = result
        assistant.toolSteps = steps
    }

    private func finish(_ assistant: MessageRecord, in thread: ThreadRecord, failure: ReplyFailure?) {
        prewarmGate.replyEnded()
        // Read before `remove`, which deletes an empty reply.
        let replyID = assistant.id
        LiveReplies.shared.end(replyID)
        endRun()
        var steps = assistant.toolSteps
        for index in steps.indices where steps[index].result == nil {
            steps[index].result = ToolResult(
                callID: steps[index].call.id, name: steps[index].call.name,
                text: ToolRowLogic.cancelledText, isError: true)
        }
        steps = SubagentLogic.settled(steps)
        if steps != assistant.toolSteps { assistant.toolSteps = steps }
        let gotReply = failure == nil && !assistant.content.isEmpty
        let compacts = AppChangeLogic.compacts(assistant.appControl)
        let ended = assistant.content.isEmpty ? nil : (id: assistant.id, text: assistant.content)
        if let failure {
            assistant.failure = failure
        } else {
            assistant.failure = nil
            if assistant.content.isEmpty && steps.isEmpty && assistant.reasoning == nil && assistant.memoryUpdates.isEmpty,
                assistant.appControl.isEmpty { remove(assistant) }
        }
        thread.updatedAt = Date()
        phase = .idle
        task = nil
        loadingModelName = nil
        refreshContext()
        if gotReply {
            settings.noteSuccessfulChat()
            extractionTask = startExtraction(after: assistant, in: thread)
        }
        do {
            try save(context)
        } catch {
            errorMessage = "Could not save the chat: \(error.localizedDescription)"
        }
        if gotReply, generatesTitles, let chat = model { titleTask = startTitle(for: thread, chat: chat) }
        if let ended, !isAway { onReplyEnded?(ended.id, ended.text) }
        if failure?.kind == .contextTooLong, retryAfterCompaction(assistant, in: thread) { return }
        agents?.replyEnded(replyID, stopped: Task.isCancelled)
        // The queue goes on when the chat is shorter.
        if failure == nil, compacts, !Task.isCancelled, compactConversation(then: { self.queueReplyEnded(failure: nil) }) != nil { return }
        queueReplyEnded(failure: failure)
    }

    private func retryAfterCompaction(_ failed: MessageRecord, in thread: ThreadRecord) -> Bool {
        guard let model, model.source == .apple, !retriedAfterCompaction,
              let plan = CompactionLogic.plan(
                messages: thread.orderedMessages.filter { $0.id != failed.id }, compaction: thread.compactions.last,
                window: windowTokens, keepRecent: CompactionLogic.keepRecentManual)
        else { return false }
        retriedAfterCompaction = true
        phase = .compacting
        let failure = failed.failure
        let failedID = failed.id
        let declined = failed.appControl.changes.filter { $0.state == .declined }
        // The agent's run goes on, so it can still be stopped and no other one may start.
        if thread.agentID != nil { LiveReplies.shared.begin(failedID) { [weak self] in self?.stop() } }
        // Strong on purpose, as in `startStream`: the run has to end also when the chat screen is gone.
        task = Task {
            let folded = await self.fold(plan, model: model, thread: thread)
            LiveReplies.shared.end(failedID)
            self.phase = .idle
            self.task = nil
            if folded, self.regenerate() != nil {
                // The user did not ask for this second try, so their no still holds in it.
                self.messages.last?.appControl.changes += declined
                return
            }
            self.agents?.replyEnded(failedID, stopped: Task.isCancelled)
            self.queueReplyEnded(failure: failure)
        }
        return true
    }

    private func deviceSkillSteps(for thread: ThreadRecord, model: ModelDescriptor) -> String? {
        let question = Self.newestQuestion(in: thread)?.content
        let skills = SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills())
        return SkillPickLogic.pick(question, from: skills, budget: PromptBudget.forModel(model).skillSteps)
    }

    var escalationModel: ModelDescriptor? { EscalationLogic.cloudModel(in: models.models) }

    @discardableResult
    func askCloudModel() -> Task<Void, Never>? {
        guard let cloud = escalationModel else { return nil }
        choose(cloud)
        return regenerate()
    }
}

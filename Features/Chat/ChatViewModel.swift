import Foundation
import Observation
import SwiftData
import UIKit

@MainActor @Observable
final class ChatViewModel {
    enum Phase: Equatable { case idle, streaming, compacting }

    var input = ""
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    private(set) var offlineToolNote: String?
    private(set) var loadingModelName: String?
    private(set) var thread: ThreadRecord?
    private(set) var focusTick = 0
    private(set) var placeholder: Range<String.Index>?
    private(set) var placeholderPresetID: String?
    private(set) var voiceTick = 0
    private(set) var thinkingEnabled = false
    private(set) var toolsDisabled = false
    private(set) var memoryOff = false
    private(set) var chatInstructions: String?
    private(set) var preferredModelID: String?
    private(set) var pending: [ChatAttachment] = []
    private(set) var ingesting = 0
    @ObservationIgnored private var ingestTasks: [Task<Void, Never>] = []
    private(set) var failedAttachmentIDs: Set<UUID> = []
    let draftThreadID = UUID()

    @ObservationIgnored var onThreadCreated: (@MainActor (UUID) -> Void)?
    /// Called when a reply with text ends, with that text, before a queued message starts the next reply. The end is an
    /// event, not a change of `isStreaming`: a queued send keeps it true from one reply to the next.
    @ObservationIgnored var onReplyEnded: (@MainActor (_ messageID: UUID, _ text: String) -> Void)?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let registry: ModelRegistry
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let models: ModelStore
    @ObservationIgnored private let save: (ModelContext) throws -> Void
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let toolHost: @MainActor (ToolContext) -> (any ToolHost)?
    @ObservationIgnored private let isOnline: @MainActor () -> Bool
    @ObservationIgnored private let skipsToolsOffline: @MainActor (ToolContext) -> Bool
    @ObservationIgnored private let webSearch: PreSearcher
    @ObservationIgnored let attachmentStore: AttachmentStore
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
    @ObservationIgnored private let approver: (any ToolApproving)?

    init(thread: ThreadRecord?, context: ModelContext, registry: ModelRegistry,
         settings: AppSettings, models: ModelStore,
         toolHost: @escaping @MainActor (ToolContext) -> (any ToolHost)? = { _ in nil },
         approver: (any ToolApproving)? = nil,
         isOnline: @escaping @MainActor () -> Bool = { true },
         skipsToolsOffline: @escaping @MainActor (ToolContext) -> Bool = { _ in false },
         webSearch: PreSearcher = .none,
         attachments: AttachmentStore = .shared,
         save: @escaping (ModelContext) throws -> Void = { try $0.save() },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.save = save
        self.now = now
        self.toolHost = toolHost
        self.approver = approver
        self.isOnline = isOnline
        self.skipsToolsOffline = skipsToolsOffline
        self.webSearch = webSearch
        self.attachmentStore = attachments
        self.thread = thread
        self.preferredModelID = thread?.modelID
        self.context = context
        self.registry = registry
        self.settings = settings
        self.models = models
        self.thinkingEnabled = thread?.thinkingEnabled ?? false
        self.toolsDisabled = thread?.toolsDisabled ?? false
        self.memoryOff = thread?.memoryOff ?? false
        self.chatInstructions = thread?.instructions
        refreshContextFraction()
        resumeWaitingRun()
    }

    var supportsThinking: Bool { model?.supportsThinking ?? false }

    var supportsTools: Bool { model?.capabilities.contains(.tools) ?? false }

    var toolsEnabled: Bool { !toolsDisabled }

    func setToolsEnabled(_ on: Bool) {
        toolsDisabled = !on
        guard let thread else { return }
        thread.toolsDisabled = !on
        try? context.save()
    }

    func setMemoryOff(_ off: Bool) {
        memoryOff = off
        guard let thread else { return }
        thread.memoryOff = off
        try? context.save()
    }

    func setChatInstructions(_ text: String?) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        chatInstructions = trimmed.isEmpty ? nil : trimmed
        guard let thread else { return }
        thread.instructions = chatInstructions
        try? context.save()
    }

    func setThinkingEnabled(_ on: Bool) {
        thinkingEnabled = on
        guard let thread else { return }
        thread.thinkingEnabled = on
        try? context.save()
    }

    var messages: [MessageRecord] {
        (thread?.messages ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    var isStreaming: Bool { phase == .streaming }

    var memoryActivity: Int { (isStreaming ? 1 : 0) | (loadingModelName == nil ? 2 : 0) }

    private var resolution: ModelStore.Resolution { models.resolve(preferred: preferredModelID) }

    var model: ModelDescriptor? { resolution.model }

    var modelNotice: String? {
        let resolution = resolution
        guard resolution.preferredUnavailable else { return nil }
        guard let fallback = resolution.model else { return "The model used earlier is unavailable. Choose another model." }
        return "The model used earlier is unavailable. Using \(fallback.shortName)."
    }

    /// How many times the person picked a model in this chat. The composer gives a selection tap on each pick, not when a
    /// thread opens with its own model.
    private(set) var modelChoiceCount = 0

    func choose(_ model: ModelDescriptor) {
        modelChoiceCount += 1
        preferredModelID = model.id
        models.select(model)
        refreshContextFraction()
        guard let thread else { return }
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

    var canCompact: Bool { phase == .idle && model != nil && manualPlan() != nil }

    /// How full the model's window is with this chat (0.42 is 42%), for the meter in the chat menu. Nil when the model
    /// does not say its window. Kept, not computed: it is worked out when a reply or a compaction ends, the chat opens or
    /// the model changes, never per streamed token.
    private(set) var contextFraction: Double?

    func refreshContextFraction() {
        guard let thread, let model else {
            contextFraction = nil
            return
        }
        let live = CompactionLogic.context(messages: turns(of: thread, for: model), compaction: thread.compactions.last)
        let prompt = PromptAssembler.assemble(
            instructions: InstructionsLogic.effective(chat: chatInstructions, global: settings.systemPrompt),
            profile: memoryProfile(for: thread, model: model), summary: live.summary, turns: live.messages)
        contextFraction = CompactionLogic.contextFraction(used: prompt.total, window: CompactionLogic.window(for: model))
    }

    @discardableResult
    func compactConversation() -> Task<Void, Never>? {
        guard phase == .idle, let thread, let model = self.model, let plan = manualPlan() else { return nil }
        if blockedOffline(model) { return nil }
        phase = .compacting
        errorMessage = nil
        let task = Task { [weak self] in
            guard let self else { return }
            let folded = await self.fold(plan, model: model, thread: thread)
            if !folded, !Task.isCancelled { self.errorMessage = String(localized: "Could not shorten the conversation.") }
            self.phase = .idle
            self.refreshContextFraction()
            self.task = nil
        }
        self.task = task
        return task
    }

    private func fold(_ plan: CompactionPlan, model: ModelDescriptor, thread: ThreadRecord) async -> Bool {
        isCompacting = true
        defer { isCompacting = false }
        guard let summary = await summarize(plan, model: model), !Self.isGone(thread) else { return false }
        thread.compactions = thread.compactions + [CompactionLogic.record(summary: summary, plan: plan, now: Date())]
        // A failed save is reported by the save that ends the next reply; the summary stays in memory until then.
        try? save(context)
        return true
    }

    private func summarize(_ plan: CompactionPlan, model: ModelDescriptor) async -> String? {
        await CompactionLogic.summary(of: plan, by: registry.model(for: model), structured: model.source == .anyrouter)
    }

    /// The chat's request reached the model's trigger (agent v2 U18): what to fold first, so the reply has room. Nil without
    /// a known window. `placeholder` is the reply being written: it is in the thread already, empty, and is not part of the
    /// chat yet.
    private func automaticPlan(
        thread: ThreadRecord, model: ModelDescriptor, used: Int, maxOutput: Int?, placeholder: UUID
    ) -> CompactionPlan? {
        guard let budget = ContextBudget.of(model, maxOutput: maxOutput), used >= budget.trigger else { return nil }
        return CompactionLogic.plan(
            messages: thread.orderedMessages.filter { $0.id != placeholder }, compaction: thread.compactions.last,
            window: budget.window, keepRecent: CompactionLogic.keepRecentAutomatic)
    }

    var canSend: Bool { phase == .idle && hasContent }

    var canQueue: Bool { phase == .streaming && hasContent }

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
        if !mentions.contains(where: { $0.id == item.id }) { mentions.append(item) }
    }

    func removeMention(_ item: MentionItem) { mentions.removeAll { $0.id == item.id } }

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
        case .success(let attachment): pending.append(attachment)
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    var canRegenerate: Bool {
        guard phase == .idle, let last = messages.last else { return false }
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
        guard let model = self.model else {
            errorMessage = "Choose a model first."
            return nil
        }
        if blockedOffline(model) { return nil }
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
        pending = []
        input = ""
        let skill = presetSkill
        presetSkill = nil
        let named = mentions
        mentions = []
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

    @discardableResult
    func composerFocused() -> Task<Void, Never>? {
        let id = thread?.id ?? draftThreadID
        guard let model, prewarmGate.shouldPrewarm(model, chat: id) else { return nil }
        let chatModel = registry.model(for: model)
        return Task { await chatModel.prewarm(chat: id) }
    }

    func enqueue() {
        guard canQueue, let thread, let adopted = adoptPending(into: thread.id) else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = QueueItem(text: text, attachments: adopted, mentions: mentions.map { QueuedMention($0) }, presetSkill: presetSkill)
        storeQueue(QueueLogic.enqueue(thread.queue, item))
        pending = []
        input = ""
        presetSkill = nil
        mentions = []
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
            return false
        }
        if blockedOffline(model) { return false }
        models.telemetry.track(.messageSent(source: model.source))
        let user = MessageRecord(role: .user, content: item.text)
        context.insert(user)
        user.thread = thread
        user.attachments = item.attachments
        retriedAfterCompaction = false
        let memory = MemoryStore(context: context).remember(item.text, messageID: user.id, thread: thread, source: model.source, settings: settings)
        _ = startStream(model: model, thread: thread, mentions: item.mentionItems, memory: memory, presetSkill: item.presetSkill)
        return true
    }

    var presetNeedingChoices: PromptPreset?

    var nextSendFromClipboard = false

    private(set) var pasteOffered = false
    private(set) var pastedBlock = ""
    /// Text the app put in the composer itself (a preset, a Shortcut). The change that brings exactly this text is not a paste.
    @ObservationIgnored private var ownText: String?

    /// The bundled skill the preset in the composer names. Its steps go with the next send, then it is gone; any other fill,
    /// or an emptied composer, drops it.
    @ObservationIgnored private var presetSkill: String?

    func armSkill(_ name: String?) { presetSkill = name }

    func fill(_ text: String) {
        presetSkill = nil
        input = text
        ownText = text
        pasteOffered = false
        placeholder = nil
        placeholderPresetID = nil
        focusTick += 1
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
        if new.isEmpty { presetSkill = nil }
        let pasted = new == own ? nil : PasteOfferLogic.pastedText(from: old, to: new)
        pasteOffered = pasted != nil
        pastedBlock = pasted ?? ""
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

    @discardableResult
    func useClipboard(_ preset: PromptPreset, text: String) -> Task<Void, Never>? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        if preset.hasOptions {
            fill(body)
            presetNeedingChoices = preset
            return nil
        }
        fill(PasteOfferLogic.apply(preset, to: body))
        armSkill(preset.skill)
        return send()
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
        fill(PresetOptionsLogic.composerText(preset, selection: selection, message: message))
        armSkill(preset.skill)
        return send()
    }

    @discardableResult
    func start(_ request: InboundChat, preset: PromptPreset?) -> Task<Void, Never>? {
        if !request.files.isEmpty { attachFiles(request.files) }
        if request.asksForText, let preset {
            fill(InboundChatLogic.composerText(preset: nil, text: request.text))
            presetNeedingChoices = preset
            return nil
        }
        fill(InboundChatLogic.composerText(preset: preset, text: request.text))
        armSkill(preset?.skill)
        if request.startsVoice { voiceTick += 1 }
        return request.sendNow ? send() : nil
    }

    @discardableResult
    func sendNow(_ preset: PromptPreset) -> Task<Void, Never>? {
        guard phase == .idle else { return nil }
        input = preset.resolvedPrompt
        armSkill(preset.skill)
        return send()
    }

    func stop() {
        task?.cancel()
    }

    @discardableResult
    func regenerate() -> Task<Void, Never>? {
        guard canRegenerate, let thread, let model = self.model else { return nil }
        if blockedOffline(model) { return nil }
        var memory: [MemoryUpdate] = []
        if let last = messages.last, last.role == .assistant {
            memory = last.memoryUpdates
            remove(last)
        }
        guard messages.last?.role == .user else { return nil }
        let skill = SkillPickLogic.presetName(in: messages.last?.injectedContext)
        return startStream(model: model, thread: thread, memory: memory, presetSkill: skill)
    }

    private func blockedOffline(_ model: ModelDescriptor) -> Bool {
        guard !isOnline(), OfflineLogic.needsNetwork(model) else { return false }
        errorMessage = OfflineLogic.modelMessage(for: model, suggestion: OfflineLogic.suggestedModel(in: models.models))
        return true
    }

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
        context.insert(created)
        thread = created
        onThreadCreated?(created.id)
        return created
    }

    static func toolContext(for thread: ThreadRecord, modelSource: ModelSource? = nil) -> ToolContext {
        let all = thread.messages.flatMap { $0.attachments }
        let user = thread.messages.filter { $0.role == .user }
        let texts = user.flatMap { [$0.content] + $0.attachments.compactMap(\.extractedText) }
        return ToolContext(attachments: all, userTexts: texts, modelSource: modelSource)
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
        routedNames: [String]? = nil
    ) -> Task<Void, Never> {
        phase = .streaming
        errorMessage = nil
        // A local model serves one request at a time: the title waits for a quieter moment (the next reply asks again).
        titleTask?.cancel()
        loadingModelName = (model.source == .gguf || model.source == .mlx) ? model.shortName : nil
        thread.modelID = model.id
        preferredModelID = model.id
        let assistant = resuming?.reply ?? MessageRecord(role: .assistant, content: "", modelName: model.shortName, modelID: model.id)
        if resuming == nil {
            assistant.thinkingWasOn = thinkingEnabled
            assistant.toolsWereOn = toolsEnabled
        }
        // Read before the reply can be deleted with its chat: a deleted record must not be read.
        let replyID = assistant.id
        LiveReplies.shared.begin(replyID)
        let recalled = memoryRecall(for: thread, model: model)
        let instructions = InstructionsLogic.effective(chat: chatInstructions, global: settings.systemPrompt)
        let profile = memoryProfile(for: thread, model: model)
        let recallBlock = MemoryRecallLogic.block(recalled)
        let offersSkills = model.source == .anyrouter && toolsEnabled && model.capabilities.contains(.tools)
        let offered = offersSkills ? SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills()) : []
        let skills = offersSkills ? SkillLogic.index(offered, budget: PromptBudget.forModel(model).skills) : nil
        let budget = PromptBudget.forModel(model)
        let presetSteps = SkillPickLogic.preset(presetSkill, budget: model.source == .anyrouter ? budget.skills : budget.skillSteps)
        let deviceSkill = presetSteps == nil && model.source != .anyrouter && toolsEnabled && mentions.isEmpty
            ? deviceSkillSteps(for: thread, model: model) : nil
        let question = thread.messages.filter { $0.role == .user }.max { $0.createdAt < $1.createdAt }
        if resuming == nil {
            question?.injectedContext = PromptAssembler.injectedContext(recallBlock, presetSteps ?? deviceSkill, ComposerMention.hint(for: mentions))
        }
        let live = CompactionLogic.context(messages: turns(of: thread, for: model).filter { $0.id != replyID }, compaction: thread.compactions.last)
        let prompt = PromptAssembler.assemble(
            instructions: instructions, profile: profile, skills: skills, summary: live.summary, turns: live.messages)
        let history = prompt.messages
        context.insert(assistant)
        assistant.thread = thread
        let run = resuming?.run ?? AgentRunRecord(threadID: thread.id, messageID: replyID, modelID: model.id)
        context.insert(run)
        self.run = run
        if resuming == nil {
            assistant.memoryUpdates = memory
            assistant.memoryHits = recalled.map { MemoryHit(memoryID: $0.candidate.id, text: $0.candidate.text) }
        }
        assistant.failure = ReplyFailure(kind: .interrupted, detail: String(localized: "The app closed while this reply was being written."))
        try? save(context)
        let params = settings.generationParams
        let system = prompt.systemPrompt
        let autoPlan = resuming == nil ? automaticPlan(thread: thread, model: model, used: prompt.total, maxOutput: params.maxTokens, placeholder: assistant.id) : nil
        compactionNote = nil
        var host: (any ToolHost)?
        offlineToolNote = nil
        let chatModel = registry.model(for: model).using(CloudCacheMiddleware(sessionID: thread.id))
        if (toolsEnabled || !mentions.isEmpty) && model.capabilities.contains(.tools) {
            var toolContext = Self.toolContext(for: thread, modelSource: model.source)
            toolContext.contextLength = model.contextLength
            toolContext.forcedSourceIDs = ComposerMention.forcedSourceIDs(of: mentions)
            toolContext.onlyForced = !toolsEnabled
            toolContext.listsFileTools = model.source == .anyrouter
            toolContext.isOffline = !isOnline()
            if model.source == .anyrouter, settings.useMemory, !thread.memoryOff {
                toolContext.memoryTools = ChatMemoryTools(context: context, thread: thread, reply: assistant, settings: settings).tools
            }
            if offersSkills {
                toolContext.memoryTools.append(ReadSkillTool(skills: offered))
                toolContext.memoryTools.append(ProposeSkillTool(store: SkillProposalStore(context: context, reply: assistant)))
            }
            let notes = model.source == .anyrouter ? ChatNotes(context: context, thread: thread) : nil
            if let notes { toolContext.memoryTools.append(NotesTool(notes: notes)) }
            if model.source == .anyrouter { toolContext.memoryTools += ArtifactStore(context: context, reply: assistant).tools }
            toolContext.approver = approver.map { recordingApprover($0, run: run, reply: assistant) }
            let picksAgain = thread.toolPick.isEmpty || thread.toolPickCompactions != thread.compactions.count
            if model.source != .anyrouter, let asked = question?.content {
                if picksAgain, let routedNames {
                    toolContext.toolPick = .kept(routedNames)
                } else {
                    toolContext.toolPick = picksAgain ? .fresh(question: asked) : .kept(thread.toolPick)
                }
            }
            let runID = run.id
            let subagent = model.source == .anyrouter && toolsEnabled && subagentsEnabled() ? subagentRunner(chatModel, thread: thread, runID: runID) : nil
            host = toolHost(toolContext).map { base -> any ToolHost in
                if model.source != .anyrouter, picksAgain {
                    thread.toolPick = base.specs.map(\.name)
                    thread.toolPickCompactions = thread.compactions.count
                }
                let all = subagent.map { SubagentHost(base: base, runner: $0) as any ToolHost } ?? base
                thread.toolSnapshot = ToolSnapshotLogic.extended(thread.toolSnapshot, with: all.specs.map(\.name))
                return RunRecordingHost(
                    base: all, order: thread.toolSnapshot,
                    round: { [weak self] text, calls in self?.noteRound(text, calls, runID: runID) },
                    recite: { notes?.recitation },
                    ended: { [weak self] rounds in self?.noteSent(rounds, replyID: replyID) })
            }
            if skipsToolsOffline(toolContext) { offlineToolNote = OfflineLogic.toolNote }
        }
        let tools = host?.specs.isEmpty == false ? host : nil
        var grounding: (query: String, context: ToolContext)?
        if toolsEnabled, resuming == nil, tools == nil, WebGrounding.appliesTo(model.source), webSearch.isOn(model.source),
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
        let earlyStream = groundingPlan == nil && autoPlan == nil
            ? Self.opening(
                Agent(model: chatModel, prompt: ModelPrompt(system: system, messages: history), host: tools, settings: params),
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
                if let plan = groundingPlan,
                    let results = await self.ground(query: plan.query, context: plan.context, assistant: assistant) {
                    question?.injectedContext = PromptAssembler.injectedContext(results, question?.injectedContext)
                    try? self.save(self.context)
                }
                // The request as the chat is saved now. The system message stays as it was: a summary goes with the first
                // kept question.
                let rebuilt = CompactionLogic.context(
                    messages: self.turns(of: thread, for: model).filter { $0.id != assistant.id }, compaction: thread.compactions.last)
                let sent = PromptAssembler.assemble(
                    instructions: instructions, profile: profile, skills: skills, summary: rebuilt.summary, turns: rebuilt.messages).messages
                stream = Agent(model: chatModel, prompt: ModelPrompt(system: system, messages: sent), host: tools, settings: params).run()
            }
            var failure: ReplyFailure?
            var firstTokenSeen = false
            var reported: ResponseMetadata?
            var tokens: Usage?
            var ttftMs: Int?
            // A fast local model makes 50 tokens a second, in bursts; the reply shows them at a steady pace (TextPacer).
            let pending = PacedText(smooth: !UIAccessibility.isReduceMotionEnabled, clock: clock) { assistant.content += $0 }
            pending.start()
            defer { pending.stop() }
            var splitter = ReasoningSplitter()
            var thoughts = ReasoningRecorder()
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
            var checkpoint = AgentRunLogic.Checkpoint(node: .generate, round: run.round)
            var toolStarts: [String: TimeInterval] = [:]
            var toolMs = 0
            do {
                for try await delta in stream {
                    if Task.isCancelled { continue }
                    if Self.isGone(assistant) || Self.isGone(thread) { break }
                    if case .text = delta {} else { pending.flush() }
                    switch delta {
                    case .reasoning(let piece):
                        self.loadingModelName = nil
                        showThoughts(piece)
                    case .text(let piece):
                        let split = splitter.feed(piece)
                        if !split.reasoning.isEmpty {
                            self.loadingModelName = nil
                            showThoughts(split.reasoning)
                        }
                        if split.text.isEmpty { continue }
                        endThoughts()
                        if !firstTokenSeen {
                            firstTokenSeen = true
                            self.loadingModelName = nil
                            ttftMs = Self.milliseconds(clock() - startedAt)
                            telemetry.track(.firstTokenMs(TelemetryEvent.milliseconds(ContinuousClock.now - started), source: source))
                        }
                        pending.add(split.text)
                    case .toolCall(let call):
                        endThoughts()
                        let step = ToolStep(call: call, result: nil, sourceID: tools?.sourceID(forTool: call.name))
                        assistant.toolSteps = AgentRunLogic.adding(step, to: assistant.toolSteps)
                        toolStarts[call.id] = clock()
                    case .toolResult(let result):
                        Self.fill(result, in: assistant)
                        if let start = toolStarts.removeValue(forKey: result.callID) { toolMs += Self.milliseconds(clock() - start) }
                    case .usage(let usage): tokens = usage
                    case .metadata(let metadata): reported = metadata
                    case .finish, .wrote: break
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
            let rest = splitter.finish()
            if !rest.reasoning.isEmpty { showThoughts(rest.reasoning) }
            if !rest.text.isEmpty { pending.add(rest.text) }
            pending.flush()
            endThoughts()
            if thoughts.trace != nil { assistant.reasoning = thoughts.trace }
            if !assistant.content.isEmpty || !assistant.toolSteps.isEmpty || assistant.reasoning != nil {
                assistant.metadata = Self.finalMetadata(
                    reported, tokens: tokens, model: model, ttftMs: ttftMs,
                    totalMs: Self.milliseconds(clock() - startedAt), toolMs: toolMs,
                    toolCostUSD: assistant.toolSteps.compactMap { $0.result?.costUSD }.reduce(0, +),
                    toolTokens: SubagentLogic.spentTokens(assistant.toolSteps),
                    nameOf: { id in knownModels.first { $0.wireID == id }?.displayName })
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

    func resumeWaitingRun() {
        guard phase == .idle, let thread,
            let run = (try? context.fetch(FetchDescriptor<AgentRunRecord>()))?
                .first(where: { $0.threadID == thread.id && $0.status == .awaitingApproval }),
            let reply = thread.messages.first(where: { $0.id == run.messageID }),
            !LiveReplies.shared.ids.contains(reply.id),
            let model = models.models.first(where: { $0.id == run.modelID })
        else { return }
        _ = startStream(model: model, thread: thread, resuming: (reply, run))
    }

    private func recordingApprover(_ base: any ToolApproving, run: AgentRunRecord, reply: MessageRecord) -> RunRecordingApprover {
        let runID = run.id
        return RunRecordingApprover(
            base: base, decided: AgentRunLogic.decided(reply.toolSteps),
            asking: { [weak self] request in self?.noteAsking(request, runID: runID) },
            answered: { [weak self] request, decision in self?.noteAnswer(request, decision, runID: runID) })
    }

    private func liveRun(_ id: UUID) -> AgentRunRecord? {
        guard let run, run.id == id, !Self.isGone(run) else { return nil }
        return run
    }

    private func subagentRunner(_ model: any ChatModel, thread: ThreadRecord, runID: UUID) -> SubagentRunner? {
        guard model.traits.runsSubagents else { return nil }
        var toolContext = Self.toolContext(for: thread, modelSource: model.descriptor.source)
        toolContext.isOffline = !isOnline()
        toolContext.approver = approver
        guard let tools = toolHost(toolContext).map({ SubagentToolHost(base: $0) }), SubagentLogic.canResearch(tools.specs) else { return nil }
        let params = settings.generationParams
        return SubagentRunner(
            model: model, settings: params, tools: tools,
            onSteps: { [weak self] call, steps in self?.noteSubagent(steps, of: call, runID: runID) })
    }

    private func noteSubagent(_ steps: [ToolStep], of call: ToolCall, runID: UUID) {
        guard let run = liveRun(runID), let reply = thread?.messages.first(where: { $0.id == run.messageID }) else { return }
        reply.toolSteps = SubagentLogic.nesting(steps, under: call, in: reply.toolSteps)
    }

    /// The rounds the reply's run sent and its answer, for the next turn on this model to send again (agent v2 U5b). The
    /// rounds stay as sent, reasoning included, so the next request starts with the last one; the answer was never sent,
    /// so it goes back without its reasoning.
    private func noteSent(_ rounds: [AgentRound], replyID: UUID) {
        guard let reply = thread?.messages.first(where: { $0.id == replyID }), !Self.isGone(reply) else { return }
        var kept = rounds
        if let last = kept.indices.last { kept[last].text = ReasoningSplitter.answer(kept[last].text) }
        reply.sentRounds = kept
    }

    private func noteRound(_ text: String, _ calls: [ToolCall], runID: UUID) {
        guard let run = liveRun(runID) else { return }
        run.state.rounds.append(AgentSavedRound(text: text, calls: calls))
        try? save(context)
    }

    private func noteAsking(_ request: ToolApprovalRequest, runID: UUID) {
        guard let run = liveRun(runID) else { return }
        run.status = .awaitingApproval
        run.node = .approve
        run.state.sideEffects[request.call.id] = request.spec.sideEffect
        run.updatedAt = Date()
        try? save(context)
    }

    private func noteAnswer(_ request: ToolApprovalRequest, _ decision: ToolDecision, runID: UUID) {
        guard let run = liveRun(runID), let reply = thread?.messages.first(where: { $0.id == run.messageID }) else { return }
        reply.toolSteps = AgentRunLogic.approving(request.call, decision, in: reply.toolSteps)
        run.status = .running
        run.node = .act
        run.updatedAt = Date()
        try? save(context)
    }

    func turns(of thread: ThreadRecord, for model: ModelDescriptor) -> [ModelMessage] {
        var steps: [UUID: [ToolStep]] = [:]
        var sent: [UUID: [AgentRound]] = [:]
        for message in thread.messages {
            steps[message.id] = message.toolSteps
            if message.modelID == model.id { sent[message.id] = message.sentRounds }
        }
        let scopes = MemoryStore(context: context).items.map { (id: $0.id, scope: $0.scope) }
        let memoryOn = settings.useMemory && !thread.memoryOff
        let contexts = PromptAssembler.replayed(thread.messages.sorted { $0.createdAt < $1.createdAt }, for: model.id) { reply in
            MemoryRecallLogic.mayResend(
                reply.memoryHits, scopes: scopes, memoryOn: memoryOn, toCloud: MemoryProfileLogic.isCloud(model),
                deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats)
        }
        return ToolDigestLogic.turns(thread.orderedMessages, steps: steps, sent: sent).map { PromptAssembler.sent($0, context: contexts[$0.id]) }
    }

    /// A deleted record (or one whose context is gone) must not be read or written: SwiftData traps on it.
    static func isGone(_ model: some PersistentModel) -> Bool {
        model.isDeleted || model.modelContext == nil
    }

    private func abandon(_ replyID: UUID) {
        LiveReplies.shared.end(replyID)
        endRun()
        phase = .idle
        task = nil
        loadingModelName = nil
    }

    private func endRun() {
        if let run, !Self.isGone(run) { context.delete(run) }
        run = nil
    }

    nonisolated static let textInterval: TimeInterval = 0.05

    static func milliseconds(_ seconds: TimeInterval) -> Int { max(0, Int((seconds * 1000).rounded())) }

    static func finalMetadata(
        _ reported: ResponseMetadata?, tokens: Usage?, model: ModelDescriptor,
        ttftMs: Int?, totalMs: Int, toolMs: Int = 0, toolCostUSD: Decimal = 0, toolTokens: (prompt: Int, completion: Int) = (0, 0),
        nameOf: (String) -> String?
    ) -> ResponseMetadata {
        var metadata = reported ?? ResponseMetadata()
        if model.source != .anyrouter {
            metadata.servedModelID = model.id
            metadata.servedModelName = model.shortName
            metadata.provider = "On device"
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
        guard let answer = await webSearch.search(query, context) else {
            assistant.toolSteps.removeAll { $0.call.id == call.id }
            return nil
        }
        Self.fill(ToolResult(callID: call.id, name: call.name, text: answer.text, isError: answer.isError), in: assistant)
        return answer.isError ? nil : WebGrounding.context(for: WebGrounding.parse(answer.text))
    }

    private static func fill(_ result: ToolResult, in assistant: MessageRecord) {
        var steps = assistant.toolSteps
        guard let index = steps.firstIndex(where: { $0.call.id == result.callID }) else { return }
        steps[index].result = result
        assistant.toolSteps = steps
    }

    private func finish(_ assistant: MessageRecord, in thread: ThreadRecord, failure: ReplyFailure?) {
        prewarmGate.replyEnded()
        LiveReplies.shared.end(assistant.id)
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
        // Read before `remove`, which deletes an empty reply.
        let ended = assistant.content.isEmpty ? nil : (id: assistant.id, text: assistant.content)
        if let failure {
            assistant.failure = failure
        } else {
            assistant.failure = nil
            if assistant.content.isEmpty && steps.isEmpty && assistant.reasoning == nil && assistant.memoryUpdates.isEmpty { remove(assistant) }
        }
        thread.updatedAt = Date()
        phase = .idle
        task = nil
        loadingModelName = nil
        refreshContextFraction()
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
        if let ended { onReplyEnded?(ended.id, ended.text) }
        if failure?.kind == .contextTooLong, retryAfterCompaction(assistant, in: thread) { return }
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
        task = Task { [weak self] in
            guard let self else { return }
            let folded = await self.fold(plan, model: model, thread: thread)
            self.phase = .idle
            self.task = nil
            if folded { self.regenerate() } else { self.queueReplyEnded(failure: failure) }
        }
        return true
    }

    private func memoryProfile(for thread: ThreadRecord, model: ModelDescriptor) -> String? {
        let items = MemoryStore(context: context).items.map {
            MemoryProfileLogic.Item(id: $0.id, kind: $0.kind, text: $0.text, scope: $0.scope, createdAt: $0.createdAt)
        }
        if thread.profileSnapshot == nil { thread.profileSnapshot = MemoryProfileLogic.frozen(items) }
        guard settings.useMemory, !thread.memoryOff, let frozen = thread.profileSnapshot else { return nil }
        return MemoryProfileLogic.render(
            items, frozen: frozen, toCloud: MemoryProfileLogic.isCloud(model),
            deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats, budget: PromptBudget.forModel(model).profile)
    }

    private func memoryRecall(for thread: ThreadRecord, model: ModelDescriptor) -> [MemoryRecallLogic.Hit] {
        guard settings.useMemory, !thread.memoryOff,
              let question = thread.messages.filter({ $0.role == .user }).max(by: { $0.createdAt < $1.createdAt }) else { return [] }
        let records = MemoryStore(context: context).items.filter { record in
            (record.kind == .fact || (record.kind == .chatSummary && record.sourceThreadID != thread.id))
                && record.sourceMessageID != question.id
                && MemoryProfileLogic.allows(record.scope, toCloud: MemoryProfileLogic.isCloud(model), deviceMemoriesInCloud: settings.deviceMemoriesInCloudChats)
        }
        // At most one memory counts by meaning alone, only when it stands out 3 deviations above the rest (M7, measured in
        // CI 46119393019: 10/13 with no wrong recall and no trap, against BM25's 9/13).
        let semantic = MemoryEmbeddingLogic.strongest(
            MemoryStore(context: context).semanticScores(for: question.content, among: records, embedder: embedder))
        let hits = MemoryRecallLogic.recall(
            question.content, from: records.map { MemoryRecallLogic.Candidate(id: $0.id, text: $0.text) },
            budget: PromptBudget.forModel(model).memoryHits, semantic: semantic)
        let used = Set(hits.map(\.candidate.id))
        let now = Date()
        for record in records where used.contains(record.id) {
            record.lastUsedAt = now
            record.useCount += 1
        }
        return hits
    }

    /// After a reply from Apple's model (agent design 2.3, unit M6): when automatic saving is on and the question is a
    /// first-person statement that "remember that" did not already save, the model finds what to keep. Saved items join
    /// the reply as "Memory updated" rows with Undo. Never for GGUF or MLX: a second generation would hold the loaded model.
    private func startExtraction(after reply: MessageRecord, in thread: ThreadRecord) -> Task<Void, Never>? {
        guard let extractor, settings.useMemory, settings.saveMemoriesAutomatically, !thread.memoryOff, reply.memoryUpdates.isEmpty,
              reply.modelID.flatMap({ ModelSource(rawValue: String($0.prefix { $0 != "/" })) }) == .apple,
              let question = thread.messages.filter({ $0.role == .user && $0.createdAt <= reply.createdAt }).max(by: { $0.createdAt < $1.createdAt }),
              MemoryExtractionLogic.isFirstPersonStatement(question.content) else { return nil }
        let text = question.content
        let questionID = question.id
        return Task {
            let found = MemoryExtractionLogic.clean(await extractor.statements(in: text), message: text)
            guard !found.isEmpty, !Self.isGone(reply), !Self.isGone(thread) else { return }
            let updates = MemoryStore(context: self.context).rememberExtracted(found, messageID: questionID, thread: thread)
            guard !updates.isEmpty else { return }
            reply.memoryUpdates += updates
            try? self.save(self.context)
        }
    }

    private func deviceSkillSteps(for thread: ThreadRecord, model: ModelDescriptor) -> String? {
        let question = thread.messages.filter { $0.role == .user }.max(by: { $0.createdAt < $1.createdAt })?.content
        let skills = SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills())
        return SkillPickLogic.pick(question, from: skills, budget: PromptBudget.forModel(model).skillSteps)
    }

    @discardableResult
    func summarizeForMemory() -> Task<Void, Never>? {
        guard settings.useMemory, let thread, !thread.memoryOff, phase == .idle, let chat = model else { return nil }
        let store = MemoryStore(context: context)
        let scope = ChatSummaryLogic.scope(replyModelIDs: thread.messages.filter { $0.role == .assistant }.map(\.modelID))
        switch ChatSummaryLogic.action(
            messages: thread.orderedMessages, compactionSummary: thread.compactions.last?.summary,
            summarizedAt: store.summary(of: thread.id)?.updatedAt, changedAt: thread.updatedAt,
            chat: chat, models: models.models, isOnline: isOnline()) {
        case .skip:
            return nil
        case .store(let text):
            try? store.storeSummary(text, for: thread, scope: scope)
            return nil
        case .ask(let plan):
            return Task {
                let text = await ChatSummaryGenerator.summary(for: plan, registry: self.registry)
                if let text, !Self.isGone(thread) { try? MemoryStore(context: self.context).storeSummary(text, for: thread, scope: scope) }
            }
        }
    }

    var escalationModel: ModelDescriptor? { EscalationLogic.cloudModel(in: models.models) }

    @discardableResult
    func askCloudModel() -> Task<Void, Never>? {
        guard let cloud = escalationModel else { return nil }
        choose(cloud)
        return regenerate()
    }

    private func startTitle(for thread: ThreadRecord, chat: ModelDescriptor) -> Task<Void, Never>? {
        let plan = TitleLogic.plan(
            source: thread.titleSource, messages: thread.orderedMessages, chat: chat, models: models.models, isOnline: isOnline())
        guard let plan else { return nil }
        // Holds the view model on purpose: leaving the chat while the model writes must not lose the title.
        return Task {
            let title = await TitleGenerator.title(for: plan, registry: self.registry)
            guard let title, !Self.isGone(thread), thread.titleSource == .firstMessage else { return }
            thread.title = title
            thread.titleSource = .generated
            try? self.save(self.context)
        }
    }
}

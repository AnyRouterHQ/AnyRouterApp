import Foundation
import Observation
import SwiftData
import UIKit

/// Send, stream, stop and regenerate for one thread. A new chat has no thread until the first send.
@MainActor @Observable
final class ChatViewModel {
    enum Phase: Equatable { case idle, streaming, compacting }

    var input = ""
    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    /// Under the messages when the last request left web tools out because the device was offline.
    private(set) var offlineToolNote: String?
    /// Name of the local model that is loading or reading the prompt, until its first token arrives. Nil otherwise.
    /// The UI shows "Loading <name>…" and stays usable; Stop cancels.
    private(set) var loadingModelName: String?
    private(set) var thread: ThreadRecord?
    /// Bumps when the composer should take focus (after a preset fills it).
    private(set) var focusTick = 0
    /// The blank a preset left in `input` ("[a topic]"), for the composer to select with the focus. Nil after any other fill.
    private(set) var placeholder: Range<String.Index>?
    /// The preset whose blank `placeholder` is, for its suggested fills (`ComposerPlaceholderChoices`).
    private(set) var placeholderPresetID: String?
    /// Bumps when the composer should start dictating (a "Start voice" request).
    private(set) var voiceTick = 0
    /// Per-thread "Enable thinking"; a new chat keeps it here until the first send creates the thread.
    private(set) var thinkingEnabled = false
    private(set) var toolsDisabled = false
    /// "Don't use memory in this chat". A new chat keeps the choice until the first send creates the thread.
    private(set) var memoryOff = false
    /// Instructions for this chat only; they replace the global ones. A new chat keeps them until the first send.
    private(set) var chatInstructions: String?
    /// Model id saved on this thread. `nil` follows the default for new chats.
    private(set) var preferredModelID: String?
    /// Files and photos waiting under the composer for the next send.
    private(set) var pending: [ChatAttachment] = []
    /// Attachments still being read (images are shrunk, text and OCR are read off the main actor).
    private(set) var ingesting = 0
    /// The readers behind `ingesting`, so a caller can wait for them instead of polling.
    @ObservationIgnored private var ingestTasks: [Task<Void, Never>] = []
    /// Pending files that could not be moved into the thread at the last send. They stay pending, marked.
    private(set) var failedAttachmentIDs: Set<UUID> = []
    /// Id of the thread a first send creates, so files moved by a send that failed halfway are found again.
    let draftThreadID = UUID()

    /// Called once when the first send creates the thread.
    @ObservationIgnored var onThreadCreated: (@MainActor (UUID) -> Void)?
    /// Called when a reply with text ends, with that text, before a queued message starts the next reply. The end is an
    /// event, not a change of `isStreaming`: a queued send keeps it true from one reply to the next.
    @ObservationIgnored var onReplyEnded: (@MainActor (_ messageID: UUID, _ text: String) -> Void)?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let registry: ModelRegistry
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let models: ModelStore
    @ObservationIgnored private let save: (ModelContext) throws -> Void
    /// Seconds from any steady clock. Injected so timings are testable.
    @ObservationIgnored private let now: () -> TimeInterval
    /// Builds the tools for one request from what the chat holds: its attachments and the user's own words.
    @ObservationIgnored private let toolHost: @MainActor (ToolContext) -> (any ToolHost)?
    /// Whether the device has a connection, asked at each send.
    @ObservationIgnored private let isOnline: @MainActor () -> Bool
    /// Whether an offline request had web tools to leave out, so the chat can say so.
    @ObservationIgnored private let skipsToolsOffline: @MainActor (ToolContext) -> Bool
    /// Web search for models that run no tool loop (local GGUF and MLX).
    @ObservationIgnored private let webSearch: PreSearcher
    @ObservationIgnored let attachmentStore: AttachmentStore
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The chat screen turns this on: the first reply then asks for a short title, off the main path. Sends that no
    /// screen shows (shortcuts, tests) keep the first-message title.
    @ObservationIgnored var generatesTitles = false
    @ObservationIgnored private(set) var titleTask: Task<Void, Never>?
    /// Queue mode state, used by ChatViewModel+Queue: a "Send now" message that goes out once the stopped reply ends,
    /// whether the app is active, and whether a queued send waited for it to become active.
    @ObservationIgnored var promotedItem: QueueItem?
    @ObservationIgnored var isForeground = true
    @ObservationIgnored var sendsWhenActive = false
    /// Which chat already asked its model to get ready since the last reply (agent v2 U15).
    @ObservationIgnored private var prewarmGate = PrewarmGate()
    /// The question being answered was already retried once after folding the chat for Apple's window.
    @ObservationIgnored private var retriedAfterCompaction = false
    /// On-device sentence vectors for recall by meaning. The chat screen sets it; without it recall is BM25 alone.
    @ObservationIgnored var embedder: OnDeviceEmbedder?
    /// Settings › Integrations › AnyRouter › Subagents. Read at each send, so the switch applies to the next reply.
    @ObservationIgnored var subagentsEnabled: @MainActor () -> Bool = { true }
    /// Narrows several matches for a small model. Nil keeps the word pick. Empty means no tools.
    @ObservationIgnored var toolRouter: (@MainActor (String, [String]) async -> [String]?)?
    /// Apple's on-device model for finding what the user says about themselves after a reply (unit M6). The chat screen sets
    /// it; without it nothing is extracted.
    @ObservationIgnored var extractor: (any MemoryExtracting)?
    /// The extraction that follows the last reply, so a caller can wait for it.
    @ObservationIgnored private(set) var extractionTask: Task<Void, Never>?
    /// The run of the reply being written, saved at its step boundaries.
    @ObservationIgnored private var run: AgentRunRecord?
    /// Asks the user before a tool runs. The chat wraps it so a run that waits is saved (agent design 1.3).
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

    /// The selected model can call tools, so the composer shows the Tools switch.
    var supportsTools: Bool { model?.capabilities.contains(.tools) ?? false }

    /// Agent mode for this thread. On by default; a new chat keeps the choice until the first send creates the thread.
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

    /// Blank text removes the override, so the global instructions apply again.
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

    /// Changes when a reply starts or ends and when its local model has finished loading: the moments the memory
    /// readout can change because of this chat.
    var memoryActivity: Int { (isStreaming ? 1 : 0) | (loadingModelName == nil ? 2 : 0) }

    private var resolution: ModelStore.Resolution { models.resolve(preferred: preferredModelID) }

    /// The model the next message goes to.
    var model: ModelDescriptor? { resolution.model }

    /// One line shown when this thread's saved model cannot be used and another one takes over.
    var modelNotice: String? {
        let resolution = resolution
        guard resolution.preferredUnavailable else { return nil }
        guard let fallback = resolution.model else { return "The model used earlier is unavailable. Choose another model." }
        return "The model used earlier is unavailable. Using \(fallback.shortName)."
    }

    /// How many times the person picked a model in this chat. The composer gives a selection tap on each pick, not when a
    /// thread opens with its own model.
    private(set) var modelChoiceCount = 0

    /// Applies to the next message in this thread, is saved on the thread, and becomes the default for new chats.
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

    // MARK: Compaction

    /// A summary is being written, by hand or because the chat is filling the model's window.
    private(set) var isCompacting = false
    /// Said under the messages when the chat could not be shortened and goes out as it is. Cleared by the next send.
    private(set) var compactionNote: String?

    /// What the last reply row says while the chat is being shortened, in place of the typing dots.
    var statusNote: String? { isCompacting ? String(localized: "Shortening the conversation…") : nil }

    var compactions: [Compaction] {
        guard let thread else { return [] }
        return thread.compactions
    }

    private var windowTokens: Int? { model.flatMap { CompactionLogic.window(for: $0) } }

    /// The messages a compaction by hand would fold, or nil when the chat is too short to gain from it.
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

    /// "Compact conversation" in the chat menu: folds the older messages into a summary written by the current model.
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

    /// Asks the model for the summary of `plan` and keeps it with the thread. False when nothing came back.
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

    /// While a reply streams, Send keeps the message in the queue instead.
    var canQueue: Bool { phase == .streaming && hasContent }

    private var hasContent: Bool {
        ingesting == 0 && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty)
    }

    // MARK: Attachments

    /// Under the composer: pending photos and a model that cannot see them.
    var attachmentNote: String? {
        AttachmentLogic.note(for: pending, model: model, alternative: AttachmentLogic.visionAlternative(in: models.models))
    }

    /// A vision model to switch to, offered next to the note.
    var visionAlternative: ModelDescriptor? {
        attachmentNote == nil ? nil : AttachmentLogic.visionAlternative(in: models.models)
    }

    func switchToVisionModel() {
        if let alternative = visionAlternative { choose(alternative) }
    }

    /// Photos or camera images as the bytes the system gave us.
    func attachImages(_ images: [(data: Data, filename: String)]) {
        add(images.count) { store, index in try await AttachmentIngest.image(from: images[index].data, filename: images[index].filename, store: store) }
    }

    /// Files from the Files importer.
    func attachFiles(_ urls: [URL]) {
        add(urls.count) { store, index in try await AttachmentIngest.file(at: urls[index], store: store) }
    }

    /// Text read from a photo (Read text in the + menu), waiting for the user to choose what to do with it.
    var scannedText: ScannedText?

    /// Reads the text in photos on the device. Nothing is attached: the text goes to a sheet, then the composer.
    func readText(from images: [Data]) {
        guard !images.isEmpty else { return }
        ingesting += 1
        ingestTasks.append(Task { [weak self] in
            let texts = await TextExtraction.texts(inImages: images)
            self?.finishReading(texts)
        })
    }

    /// Returns when every attachment and scan started so far has been read, or has failed.
    func finishIngesting() async {
        let running = ingestTasks
        ingestTasks.removeAll()
        for task in running { await task.value }
    }

    private func finishReading(_ texts: [String]) {
        ingesting -= 1
        if texts.isEmpty {
            errorMessage = OCRLogic.noTextMessage
        } else {
            scannedText = ScannedText(text: OCRLogic.join(texts))
        }
    }

    /// The scan goes into the composer, with a preset's prompt (and the user's picks) in front when one was chosen.
    func useScan(_ preset: PromptPreset?, selection: PresetSelection, text: String) {
        scannedText = nil
        if let preset {
            fill(PresetOptionsLogic.composerText(preset, selection: selection, message: text))
        } else {
            fill(OCRLogic.appended(text, to: input))
        }
    }

    // MARK: @ mentions

    /// Plugins and files the user named with @ for the next message. The send takes them.
    private(set) var mentions: [MentionItem] = []

    /// Files the @ list offers: those waiting under the field, then those of this chat.
    var mentionableFiles: [ChatAttachment] {
        var seen = Set<UUID>()
        return (pending + messages.flatMap(\.attachments)).filter { seen.insert($0.id).inserted }
    }

    /// Takes the "@words" out of the field and keeps the choice as a chip.
    func addMention(_ item: MentionItem) {
        let cleaned = ComposerMention.removingQuery(from: input)
        if cleaned != input {
            input = cleaned
            ownText = cleaned
        }
        if !mentions.contains(where: { $0.id == item.id }) { mentions.append(item) }
    }

    func removeMention(_ item: MentionItem) { mentions.removeAll { $0.id == item.id } }

    /// A preset chosen in the @ list: the "@words" leave the field, and the preset opens its choices with the rest of
    /// the field as the message.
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

    /// Starts one reader per item; each result lands in `pending` in the order the items were picked.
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

    /// The last reply can be regenerated, and a failed send can be retried.
    var canRegenerate: Bool {
        guard phase == .idle, let last = messages.last else { return false }
        return last.role == .assistant || last.role == .user
    }

    func dismissError() { errorMessage = nil }

    /// Shows a message in the banner above the composer, for what the chat cannot do right now.
    func showError(_ message: String) { errorMessage = message }

    /// The title of a chat whose first message is only files: the first file's name.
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
        return Task { @MainActor in
            let routed = await self.routedToolNames(model: model, question: text)
            await self.startStream(
                model: model, thread: thread, mentions: named, memory: memory, presetSkill: skill, routedNames: routed
            ).value
        }
    }

    /// The composer took focus: Apple's on-device model loads for the chat's next turn while the person types. Nothing for any
    /// other model, and nothing again until a reply has used the model.
    @discardableResult
    func composerFocused() -> Task<Void, Never>? {
        let id = thread?.id ?? draftThreadID
        guard let model, prewarmGate.shouldPrewarm(model, chat: id) else { return nil }
        let chatModel = registry.model(for: model)
        return Task { await chatModel.prewarm(chat: id) }
    }

    /// Keeps the typed message for when the reply ends (see ChatViewModel+Queue).
    func enqueue() {
        guard canQueue, let thread, let adopted = adoptPending(into: thread.id) else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        storeQueue(QueueLogic.enqueue(thread.queue, QueueItem(text: text, attachments: adopted)))
        pending = []
        input = ""
        presetSkill = nil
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
        _ = startStream(model: model, thread: thread, memory: memory)
        return true
    }

    /// A preset with pickers (tone, language) waits here for the user's choices. The chat screen shows its sheet.
    var presetNeedingChoices: PromptPreset?

    /// The next send is a quick action on the clipboard: the user message gets the clipboard badge.
    var nextSendFromClipboard = false

    /// True while presets are offered for a paste: set by a paste into the composer, cleared by the next edit that is
    /// not a paste, by a send, and by a choice.
    private(set) var pasteOffered = false
    /// The block that was pasted, for `PasteLogic.detect`. Only meaningful while `pasteOffered`.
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

    /// The suggested fills for the selected blank. Empty once the person typed over it: its words no longer match.
    var placeholderChoices: [String] {
        guard let blank = placeholder, let id = placeholderPresetID, blank.upperBound <= input.endIndex else { return [] }
        return ComposerPlaceholderChoices.choices(for: id, placeholder: String(input[blank]))
    }

    /// Puts a suggested fill in place of the selected blank and selects the next blank, if the prompt has one.
    func fillPlaceholder(_ choice: String) {
        guard let blank = placeholder, blank.upperBound <= input.endIndex else { return }
        let step = ComposerPlaceholderChoices.fill(choice, in: input, replacing: blank)
        input = step.text
        ownText = step.text
        placeholder = step.next
        if step.next == nil { placeholderPresetID = nil }
        focusTick += 1
    }

    /// The composer calls this for every change of `input`. A big block that appears at once is a paste.
    func inputChanged(from old: String, to new: String) {
        let own = ownText
        ownText = nil
        if new.isEmpty { presetSkill = nil }
        let pasted = new == own ? nil : PasteOfferLogic.pastedText(from: old, to: new)
        pasteOffered = pasted != nil
        pastedBlock = pasted ?? ""
    }

    /// Applies a preset to what was pasted: the composer gets the prompt, then the text, ready to edit or send.
    func applyToPaste(_ preset: PromptPreset) {
        if preset.hasOptions {
            // A preset with pickers (Reply to this) asks for its choices, with the pasted text as the message.
            pasteOffered = false
            presetNeedingChoices = preset
        } else {
            fill(PasteOfferLogic.apply(preset, to: input))
            armSkill(preset.skill)
        }
    }

    /// A preset tapped in the clipboard row, with the text read from the clipboard. A preset with pickers opens its
    /// choices with the text as the message; any other preset goes out at once.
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

    /// Fills the composer with the preset prompt so the user can edit before sending. A preset with pickers opens
    /// its choices first.
    /// A preset into the field, never sent: the prompt into an empty field, or around what is already typed. The
    /// cursor goes to its first blank ("[a topic]"), else to the end.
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

    /// The choices are made: the prompt for them plus the message goes out as one send.
    @discardableResult
    func finishChoices(_ preset: PromptPreset, selection: PresetSelection, message: String) -> Task<Void, Never>? {
        presetNeedingChoices = nil
        fill(PresetOptionsLogic.composerText(preset, selection: selection, message: message))
        armSkill(preset.skill)
        return send()
    }

    /// A chat opened from outside the app: the composer gets the request's text and preset, and the message goes out
    /// when the request says so.
    @discardableResult
    func start(_ request: InboundChat, preset: PromptPreset?) -> Task<Void, Never>? {
        if !request.files.isEmpty { attachFiles(request.files) }
        if !request.readsTextFrom.isEmpty { readText(from: request.readsTextFrom.compactMap { try? Data(contentsOf: $0) }) }
        if request.asksForText, let preset {
            // The preset's sheet has the system Paste button; the text so far is its message.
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
        // The new reply keeps the rows of what the question saved to memory, so Undo stays at hand.
        var memory: [MemoryUpdate] = []
        if let last = messages.last, last.role == .assistant {
            memory = last.memoryUpdates
            remove(last)
        }
        guard messages.last?.role == .user else { return nil }
        // The question keeps the steps it was sent with, so a new reply gets them again.
        let skill = SkillPickLogic.presetName(in: messages.last?.injectedContext)
        return startStream(model: model, thread: thread, memory: memory, presetSkill: skill)
    }

    // MARK: - Private

    /// A cloud model cannot answer without a connection: say so, and name the model on the device that can.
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

    /// The chat's attachments, and only the user's own words and files as the texts a tool may trust.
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
        // The plugins and files the user named with @, and the memories that match the question, go in front of the question
        // and are stored with it (agent v2 U6); the message stays as typed.
        let recalled = memoryRecall(for: thread, model: model)
        let instructions = InstructionsLogic.effective(chat: chatInstructions, global: settings.systemPrompt)
        let profile = memoryProfile(for: thread, model: model)
        let recallBlock = MemoryRecallLogic.block(recalled)
        // Cloud models with tools get the skills index and `read_skill` (agent design 4, units K1 and K2): the bundled skills
        // and the ones the user owns and switched on.
        // An @mention keeps them, so the system message stays the same from message to message (agent v2 U7).
        let offersSkills = model.source == .anyrouter && toolsEnabled && model.capabilities.contains(.tools)
        let offered = offersSkills ? SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills()) : []
        let skills = offersSkills ? SkillLogic.index(offered, budget: PromptBudget.forModel(model).skills) : nil
        // A device engine has no `read_skill`: one matching skill's steps go in front of this question instead (unit K1).
        // A preset names its skill outright: it goes in for every model source and grants no tool.
        let budget = PromptBudget.forModel(model)
        let presetSteps = SkillPickLogic.preset(presetSkill, budget: model.source == .anyrouter ? budget.skills : budget.skillSteps)
        let deviceSkill = presetSteps == nil && model.source != .anyrouter && toolsEnabled && mentions.isEmpty
            ? deviceSkillSteps(for: thread, model: model) : nil
        // Written once per send and sent again as it is on every later turn. A resumed run keeps what its question was sent with.
        let question = thread.messages.filter { $0.role == .user }.max { $0.createdAt < $1.createdAt }
        if resuming == nil {
            question?.injectedContext = PromptAssembler.injectedContext(recallBlock, presetSteps ?? deviceSkill, ComposerMention.hint(for: mentions))
        }
        // What goes out is the summary of the folded part of the chat and the messages after it; a resumed reply is not
        // part of its own request.
        let live = CompactionLogic.context(messages: turns(of: thread, for: model).filter { $0.id != replyID }, compaction: thread.compactions.last)
        let prompt = PromptAssembler.assemble(
            instructions: instructions, profile: profile, skills: skills, summary: live.summary, turns: live.messages)
        let history = prompt.messages
        context.insert(assistant)
        assistant.thread = thread
        // The run is saved at its step boundaries (agent design 1.3, unit G2) and deleted when it ends.
        let run = resuming?.run ?? AgentRunRecord(threadID: thread.id, messageID: replyID, modelID: model.id)
        context.insert(run)
        self.run = run
        if resuming == nil {
            assistant.memoryUpdates = memory
            assistant.memoryHits = recalled.map { MemoryHit(memoryID: $0.candidate.id, text: $0.candidate.text) }
        }
        // Saved with the reply before anything streams, and cleared by `finish`: if the app is closed mid-reply, the marker
        // is what the chat finds after the next launch (agent design 1.3, unit G1). The chat ignores it while it streams.
        assistant.failure = ReplyFailure(kind: .interrupted, detail: String(localized: "The app closed while this reply was being written."))
        try? save(context)
        let params = settings.generationParams
        let system = prompt.systemPrompt
        let autoPlan = resuming == nil ? automaticPlan(thread: thread, model: model, used: prompt.total, maxOutput: params.maxTokens, placeholder: assistant.id) : nil
        compactionNote = nil
        var host: (any ToolHost)?
        offlineToolNote = nil
        // Each round of the reply, and of a subagent it starts, carries the chat's id for the provider's cache (agent v2 U16).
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
            // Cloud models keep working notes on the chat, which long runs repeat (agent design 4, unit G5).
            let notes = model.source == .anyrouter ? ChatNotes(context: context, thread: thread) : nil
            if let notes { toolContext.memoryTools.append(NotesTool(notes: notes)) }
            if model.source == .anyrouter { toolContext.memoryTools += ArtifactStore(context: context, reply: assistant).tools }
            toolContext.approver = approver.map { recordingApprover($0, run: run, reply: assistant) }
            // A device model's few tool slots go to the tools the question needs, picked at the chat's first message and
            // again after a compaction, and kept in between (agent v2 U23). Several matches can be narrowed by the
            // decision-model sidecar. No match means no tools.
            let picksAgain = thread.toolPick.isEmpty || thread.toolPickCompactions != thread.compactions.count
            if model.source != .anyrouter, let asked = question?.content {
                if picksAgain, let routedNames {
                    toolContext.toolPick = .kept(routedNames)
                } else {
                    toolContext.toolPick = picksAgain ? .fresh(question: asked) : .kept(thread.toolPick)
                }
            }
            let runID = run.id
            // Cloud models may hand a research task to a subagent on the same model (PLAN D28 S1).
            let subagent = model.source == .anyrouter && toolsEnabled && subagentsEnabled() ? subagentRunner(chatModel, thread: thread, runID: runID) : nil
            host = toolHost(toolContext).map { base -> any ToolHost in
                if model.source != .anyrouter, picksAgain {
                    thread.toolPick = base.specs.map(\.name)
                    thread.toolPickCompactions = thread.compactions.count
                }
                let all = subagent.map { SubagentHost(base: base, runner: $0) as any ToolHost } ?? base
                // The chat's tools keep their places from its first message; a tool that joins later goes at the end (agent v2 U7).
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
        // A model without a tool loop gets a search run for it when its question needs the web.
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
        // Without a search the engine is asked now, as it always was; with one it is asked once the results are in.
        // A chat that is filling the window is shortened first, so the engine is asked once the summary is in.
        let earlyStream = groundingPlan == nil && autoPlan == nil
            ? Self.opening(
                Agent(model: chatModel, prompt: ModelPrompt(system: system, messages: history), host: tools, settings: params),
                resuming: resuming?.run, reply: assistant)
            : nil
        let task = Task { [weak self] in
            let stream: AsyncThrowingStream<ModelPart, Error>
            if let earlyStream {
                stream = earlyStream
            } else {
                if let plan = autoPlan, let self, !(await self.fold(plan, model: model, thread: thread)) {
                    self.compactionNote = String(localized: "Could not shorten the conversation. It was sent as it is.")
                }
                if let plan = groundingPlan, let self,
                    let results = await self.ground(query: plan.query, context: plan.context, assistant: assistant) {
                    question?.injectedContext = PromptAssembler.injectedContext(results, question?.injectedContext)
                    try? self.save(self.context)
                }
                // The request as the chat is saved now. The system message stays as it was: a summary goes with the first
                // kept question.
                var sent = history
                if let self {
                    let rebuilt = CompactionLogic.context(
                        messages: self.turns(of: thread, for: model).filter { $0.id != assistant.id }, compaction: thread.compactions.last)
                    sent = PromptAssembler.assemble(
                        instructions: instructions, profile: profile, skills: skills, summary: rebuilt.summary, turns: rebuilt.messages).messages
                }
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
            // What the model thinks before it answers: sent as reasoning deltas, or inline as <think> in the text.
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
            // Time spent waiting on tool calls, left out of the reply's speed.
            var toolStarts: [String: TimeInterval] = [:]
            var toolMs = 0
            do {
                for try await delta in stream {
                    // A chunk that was already buffered when the user pressed stop is dropped.
                    if Task.isCancelled { continue }
                    // The thread can be deleted while it streams; stop writing into models that are gone.
                    if Self.isGone(assistant) || Self.isGone(thread) { break }
                    if case .text = delta {} else { pending.flush() }
                    switch delta {
                    case .reasoning(let piece):
                        self?.loadingModelName = nil
                        showThoughts(piece)
                    case .text(let piece):
                        let split = splitter.feed(piece)
                        if !split.reasoning.isEmpty {
                            self?.loadingModelName = nil
                            showThoughts(split.reasoning)
                        }
                        if split.text.isEmpty { continue }
                        endThoughts()
                        if !firstTokenSeen {
                            firstTokenSeen = true
                            self?.loadingModelName = nil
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
                    // A tool call and its result are step boundaries: the run is saved there, never per token.
                    if let next = AgentRunLogic.checkpoint(after: delta, from: checkpoint) {
                        checkpoint = next
                        // A call that waits for the user keeps the run at approve until the answer comes.
                        if run.status != .awaitingApproval { run.node = next.node }
                        run.round = next.round
                        run.updatedAt = Date()
                        if let self { try? self.save(self.context) }
                    }
                }
            } catch is CancellationError {
                // Stopped by the user.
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
                self?.abandon(replyID)
                return
            }
            // A tag that never closed or never opened: the held characters are what they were.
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
            self?.finish(assistant, in: thread, failure: failure)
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

    /// A run that waited for the user when the app closed goes on (agent design 1.3). The loop asks again for the waiting
    /// call, so its card comes back on its step, and Allow or Deny continues the run from `act`. Asked at init and again
    /// when the model list changes, since a chat restored at launch can open before its model is listed.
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

    /// The approver for one run: the run is saved as waiting while the card is up, and the answer lands on the call's
    /// step. An approved call that runs again after a relaunch is not asked again.
    private func recordingApprover(_ base: any ToolApproving, run: AgentRunRecord, reply: MessageRecord) -> RunRecordingApprover {
        let runID = run.id
        return RunRecordingApprover(
            base: base, decided: AgentRunLogic.decided(reply.toolSteps),
            asking: { [weak self] request in self?.noteAsking(request, runID: runID) },
            answered: { [weak self] request, decision in self?.noteAnswer(request, decision, runID: runID) })
    }

    /// The run of this reply, while it is still the one being written.
    private func liveRun(_ id: UUID) -> AgentRunRecord? {
        guard let run, run.id == id, !Self.isGone(run) else { return nil }
        return run
    }

    /// The subagent a cloud model may start, or nil when the model cannot run one or it would have no web tool. Its tools
    /// come from a host of their own: no memory or notes, and the plain approver, so its calls are not saved with the run.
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

    /// The subagent's calls so far, on the row of the call that started it.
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

    /// The chat as `model` reads it: each question starts with the context it was sent with (agent v2 U6). A reply whose
    /// tool run this model made goes back as the rounds that run sent (agent v2 U5b); any other reply that used tools ends
    /// with its tool digest (agent design 3.4).
    func turns(of thread: ThreadRecord, for model: ModelDescriptor) -> [ModelMessage] {
        var steps: [UUID: [ToolStep]] = [:]
        var sent: [UUID: [AgentRound]] = [:]
        for message in thread.messages {
            steps[message.id] = message.toolSteps
            if message.modelID == model.id { sent[message.id] = message.sentRounds }
        }
        // A question's recalled memories go again only while memory may still reach this model: a switch turned off applies
        // from the next request (agent design E8).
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

    /// The thread was deleted during the reply: nothing to save, the view model just returns to idle.
    private func abandon(_ replyID: UUID) {
        LiveReplies.shared.end(replyID)
        endRun()
        phase = .idle
        task = nil
        loadingModelName = nil
    }

    /// A run that ended has nothing left to resume.
    private func endRun() {
        if let run, !Self.isGone(run) { context.delete(run) }
        run = nil
    }

    /// Seconds between screen updates while text streams in.
    nonisolated static let textInterval: TimeInterval = 0.05

    static func milliseconds(_ seconds: TimeInterval) -> Int { max(0, Int((seconds * 1000).rounded())) }

    /// The metadata stored with a reply: what the server reported (or "On device" and cost 0 for
    /// local and Apple models), plus token counts and the timings measured here.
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
        // What the provider cache served and stored, and the cost, from the usage when the server's metadata left them out.
        if metadata.cachedTokens == nil, let read = tokens?.cacheRead, read > 0 { metadata.cachedTokens = read }
        if metadata.cacheWriteTokens == nil, let written = tokens?.cacheWrite, written > 0 { metadata.cacheWriteTokens = written }
        if metadata.costUSD == nil { metadata.costUSD = tokens?.costUSD }
        metadata.ttftMs = ttftMs
        metadata.totalMs = totalMs
        if toolMs > 0 { metadata.toolMs = toolMs }
        // Calls that spend AnyRouter credits (`decide`) count in the reply's cost, on a device reply too.
        if toolCostUSD > 0 { metadata.costUSD = (metadata.costUSD ?? 0) + toolCostUSD }
        // A subagent's requests count in the reply's tokens.
        return SubagentLogic.adding(toolTokens, to: metadata)
    }

    /// Runs the search with a row in the reply ("Searching the web for …") and returns the results to put in front of the
    /// question. Without results it returns nil, and without an answer the row is removed.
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

    /// A failed reply stays, even empty, with its failure on it: the chat shows it in place, also after a relaunch, and
    /// Retry replaces it.
    private func finish(_ assistant: MessageRecord, in thread: ThreadRecord, failure: ReplyFailure?) {
        prewarmGate.replyEnded()
        LiveReplies.shared.end(assistant.id)
        endRun()
        // Nothing is running any more, so a step without a result was cut off.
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

    /// Apple's model said the chat no longer fits its window: fold the older messages once and ask again (agent design
    /// 3.5). A second failure stays on the reply, with Shorten chat.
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

    /// The always-on memory profile for this request. The chat's first send freezes which items it uses.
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

    /// Facts and chat summaries that match the question (agent design 2.4), by the same switches and scope rules as the
    /// profile. An item saved from this very question is left out: the question already says it.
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
            // The chat may be deleted while the model works.
            guard !found.isEmpty, !Self.isGone(reply), !Self.isGone(thread) else { return }
            let updates = MemoryStore(context: self.context).rememberExtracted(found, messageID: questionID, thread: thread)
            guard !updates.isEmpty else { return }
            reply.memoryUpdates += updates
            try? self.save(self.context)
        }
    }

    /// The steps of the enabled skill that matches the question, if any fits the device budget.
    private func deviceSkillSteps(for thread: ThreadRecord, model: ModelDescriptor) -> String? {
        let question = thread.messages.filter { $0.role == .user }.max(by: { $0.createdAt < $1.createdAt })?.content
        let skills = SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills())
        return SkillPickLogic.pick(question, from: skills, budget: PromptBudget.forModel(model).skillSteps)
    }

    /// The chat loses focus: keep its summary in memory for search_chats and recall in other chats (agent design 2.3).
    /// Nothing runs for a short chat, one not changed since its last summary, or with memory off.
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

    /// The cloud model "Ask a cloud model" would use, or nil when none is usable.
    var escalationModel: ModelDescriptor? { EscalationLogic.cloudModel(in: models.models) }

    /// "Ask a cloud model": the question goes to a cloud model, after the chat showed the notice. Nil when none is usable.
    @discardableResult
    func askCloudModel() -> Task<Void, Never>? {
        guard let cloud = escalationModel else { return nil }
        choose(cloud)
        return regenerate()
    }

    /// Asks for a title while the thread still has the one cut from its first message. A failure keeps that one.
    private func startTitle(for thread: ThreadRecord, chat: ModelDescriptor) -> Task<Void, Never>? {
        let plan = TitleLogic.plan(
            source: thread.titleSource, messages: thread.orderedMessages, chat: chat, models: models.models, isOnline: isOnline())
        guard let plan else { return nil }
        // Holds the view model on purpose: leaving the chat while the model writes must not lose the title.
        return Task {
            let title = await TitleGenerator.title(for: plan, registry: self.registry)
            // The user may have renamed the chat, or deleted it, while the model wrote.
            guard let title, !Self.isGone(thread), thread.titleSource == .firstMessage else { return }
            thread.title = title
            thread.titleSource = .generated
            try? self.save(self.context)
        }
    }
}

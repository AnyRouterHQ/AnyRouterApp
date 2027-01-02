import PhotosUI
import SwiftUI
import UIKit

struct Composer: View {
    @Bindable var model: ChatViewModel
    var hasModel: Bool
    var presets: PresetStore?
    /// The bot or the channel this chat belongs to; the field then names who gets the message.
    var botName: String?
    @State private var showsPresets = false
    @State private var showsPasteDetails = false
    @State private var showsPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showsCamera = false
    @State private var showsFiles = false
    @State private var showsPluginList = false
    @State private var selection: TextSelection?
    @State private var offerDownload: LocalModelEntry?
    @State private var voiceGate: VoiceModel?
    @State private var listensAfterGate = false
    @State private var deviceNote: String?
    @State private var stopCount = 0
    /// Owned by the chat screen so a tap outside the card can dismiss the keyboard.
    var focused: FocusState<Bool>.Binding
    @Environment(AppSettings.self) private var settings
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassSpace
    @ScaledMetric(relativeTo: .body) private var scaledButtonSize: CGFloat = 44
    /// Grows up to the largest size before the accessibility ones. Past that the two buttons took the width of the field,
    /// and "Ask anything" was cut to "A…" (screenshots 51193990784).
    private var buttonSize: CGFloat { min(scaledButtonSize, 60) }
    private let fieldInset: CGFloat = 2
    private var plusSize: CGFloat { buttonSize + 2 * fieldInset }
    private var fieldRadius: CGFloat { plusSize / 2 }

    private var prompt: String {
        if !hasModel { return String(localized: "Choose a model to start") }
        return botName.map { String(localized: "Message \($0)") } ?? String(localized: "Ask anything")
    }

    // Outside `body`: inline, this binding put the modifier chain past the type checker's time limit (CI 46059650902).
    private var offerDownloadTitle: String { offerDownload.map(OfflineLogic.downloadQuestion) ?? "" }
    private var offerDownloadShown: Binding<Bool> {
        Binding(get: { offerDownload != nil }, set: { if !$0 { offerDownload = nil } })
    }
    private var cloudConsentShown: Binding<Bool> {
        Binding(get: { model.heldSend != nil }, set: { if !$0 { model.heldSend = nil } })
    }
    /// The chat stays behind the other tabs, whose fields ask for themselves.
    private var explanationShown: Binding<Bool> {
        Binding(get: { shell.selectedTab == .chats && app.dictation.showsExplanation }, set: { app.dictation.showsExplanation = $0 })
    }
    /// Who the question is about.
    private var receiver: CloudConsentLogic.Receiver { model.model.flatMap(CloudConsentLogic.receiver) ?? .anyRouter }

    private var chooseModel: StatusBanner.Fix {
        .init(title: "Choose a model") {
            model.dismissError()
            shell.chooseModel()
        }
    }

    private var openIOSSettings: StatusBanner.Fix {
        .init(title: "Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }

    private func send(_ pending: HeldSend) {
        if settings.consentNeeded(for: model.model) != nil {
            model.heldSend = pending
        } else {
            model.sendHeld(pending)
        }
    }

    @ViewBuilder private var listOverField: some View {
        if !commandRows.isEmpty {
            MentionSuggestions(
                items: commandRows, glassNamespace: glassSpace, visibleRows: commandRows.count,
                announcement: SlashLogic.announcement(commandRows),
                onPick: { item in
                    if case .command(let command) = item.kind { run(command) }
                })
        } else if let query = mentionQuery ?? (showsPluginList ? "" : nil) {
            let close: (() -> Void)? = mentionQuery == nil ? { showsPluginList = false } : nil
            MentionSuggestions(
                items: ComposerMention.filter(mentionRows, query: query), glassNamespace: glassSpace,
                prompt: mentionPrompt, emptyText: mentionEmptyText, onClose: close
            ) { item in
                if case .preset(let id) = item.kind {
                    if let preset = presets?.preset(id: id) { model.choosePreset(preset) }
                } else {
                    model.addMention(item)
                }
                showsPluginList = false
            }
        }
    }

    /// The field and what sits around it. Split from `body` so the type checker keeps up with the long modifier chain.
    private var fieldStack: some View {
        // Every glass shape of the composer (chips, @ panel, banners, +, field) in one container, so they sample together
        // and morph. Spacing 4 is under the 8 pt gaps, so neighbours stay separate shapes.
        GlassEffectContainer(spacing: 4) {
            VStack(spacing: 8) {
                listOverField
                if let error = model.errorMessage {
                    StatusBanner(text: error, fix: model.errorWantsModel ? chooseModel : nil) { model.dismissError() }
                }
                QueuedMessagesView(model: model)
                if let error = app.dictation.errorMessage {
                    StatusBanner(text: error, fix: app.dictation.needsPermission ? openIOSSettings : nil) { app.dictation.dismissError() }
                }
                if let notice = app.speaker.notice {
                    StatusBanner(text: notice) { app.speaker.dismissNotice() }
                }
                if app.dictation.isActive {
                    DictationBar(dictation: app.dictation, hub: app.voice)
                }
                if let notice = deviceNote ?? model.modelNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                if !model.pending.isEmpty || model.ingesting > 0 {
                    PendingAttachments(attachments: model.pending, ingesting: model.ingesting,
                                       failed: model.failedAttachmentIDs, store: model.attachmentStore) { model.removePending($0) }
                }
                if let note = model.attachmentNote {
                    HStack(spacing: 8) {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                        if model.visionAlternative != nil {
                            Button(AttachmentLogic.switchToVisionTitle) { model.switchToVisionModel() }
                                .font(.caption)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("composer.switch-to-vision")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
                if let suggestions, !suggestions.fills.isEmpty {
                    ComposerFillRow(choices: suggestions.fills) { model.fillPlaceholder($0) }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                } else if let presets, let suggestions {
                    ComposerSuggestionsRow(
                        suggestions: suggestions, presets: presets,
                        onClipboard: { pasteClipboard($0) },
                        onPreset: { pick($0, mode: suggestions.mode) },
                        onFollowUp: { model.fillOffered($0) },
                        onDetected: { showsPasteDetails = true },
                        onSend: { send(.preset($0)) },
                        onEditPresets: { shell.presentSettings(destination: .presets) })
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                }
                if !model.mentions.isEmpty {
                    MentionChips(mentions: model.mentions) { model.removeMention($0) }
                }
                HStack(alignment: .bottom, spacing: 8) {
                    // A message to a channel is text only.
                    if !isChannel { plusMenu }
                    HStack(alignment: .bottom, spacing: 6) {
                        TextField("", text: $model.input, selection: $selection,
                                  prompt: Text(prompt), axis: .vertical)
                            .font(.body)
                            .lineLimit(1...6)
                            .focused(focused)
                            .accessibilityIdentifier("composer.input")
                            .submitLabel(.return)
                            .onKeyPress(.return, phases: .down) { press in
                                guard !press.modifiers.contains(.shift) else { return .ignored }
                                if model.canSend { perform(.send) } else if model.canQueue { perform(.queue) }
                                return .handled
                            }
                            .padding(.vertical, 11)
                            .frame(minHeight: buttonSize)
                        trailingButton
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, fieldInset)
                    .padding(.vertical, fieldInset)
                    // A floating control over the list, so it takes glass directly (the only such place).
                    // One line is a capsule; more lines keep the same corner radius.
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: fieldRadius))
                    .contentShape(.rect(cornerRadius: fieldRadius))
                    // A tap anywhere on the field focuses it; the field is not a Button, so there is no stock control for this.
                    .onTapGesture { focused.wrappedValue = true }
                }
                // Like the system's bars, which stop growing: the messages above have the full size.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: suggestions)
        .readableWidth()
        .padding(.bottom, 8)
        .keepsKeyboardOnTap()
        .onChange(of: model.focusTick) {
            focused.wrappedValue = true
            if let blank = model.placeholder { selection = TextSelection(range: blank) }
        }
        .onChange(of: model.voiceTick) { app.dictation.begin(text: dictated, hub: app.voice) }
        .onChange(of: model.input) { old, new in
            model.inputChanged(from: old, to: new)
            if new != old { deviceNote = nil }
            if !new.isEmpty { app.clipboard.dismiss() }
            if showsPluginList, new != old { showsPluginList = false }
            if new != old { app.speaker.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { app.dictation.finish() } else { app.clipboard.check(composerEmpty: model.input.isEmpty) }
        }
        .onDisappear { app.dictation.cancel() }
        .sheet(isPresented: explanationShown, onDismiss: {
            if app.dictation.phase == .idle { app.dictation.declineExplanation() }
        }) {
            VoicePermissionSheet(onContinue: { app.dictation.confirmExplanation() }, onNotNow: { app.dictation.declineExplanation() })
        }
        .modifier(ComposerHaptics(isStreaming: model.isStreaming, stopCount: stopCount,
                                  modelChoiceCount: model.modelChoiceCount, errorMessage: model.errorMessage))
        .photosPicker(isPresented: $showsPhotos, selection: $photoItems,
                      maxSelectionCount: AttachmentLogic.maxPerMessage, matching: .images)
        .onChange(of: photoItems) { _, items in loadPhotos(items) }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraCaptureView(limit: max(1, AttachmentLogic.maxPerMessage - model.pending.count)) { photos in
                model.attachImages(photos.enumerated().map { (data: $0.element, filename: "Photo \($0.offset + 1).jpg") })
            }
        }
        // Dictation starts after the cover is gone, so its first-use permission sheet is not dropped.
        .fullScreenCover(item: $voiceGate, onDismiss: {
            guard listensAfterGate else { return }
            listensAfterGate = false
            app.dictation.begin(text: dictated, hub: app.voice)
        }) { offer in
            VoiceModeGate(
                model: offer, downloader: app.voice.downloader,
                onReady: {
                    app.voice.select(offer)
                    listensAfterGate = true
                    voiceGate = nil
                },
                onNotNow: {
                    app.voice.settings.voiceModeDeclined = true
                    voiceGate = nil
                })
        }
    }

    var body: some View {
        fieldStack
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: AttachmentLogic.importableTypes,
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.attachFiles(urls) }
        }
        .confirmationDialog(
            offerDownloadTitle, isPresented: offerDownloadShown, titleVisibility: .visible, presenting: offerDownload
        ) { entry in
            Button("Download") {
                app.hub.download(entry)
                deviceNote = OfflineLogic.downloadingMessage(entry)
            }
        } message: { entry in
            Text(OfflineLogic.downloadMessage(entry))
        }
        .alert(receiver.title, isPresented: cloudConsentShown, presenting: model.heldSend) { pending in
            Button(CloudConsentLogic.allowTitle) {
                settings.allow(receiver)
                send(pending)
            }
            .accessibilityIdentifier("cloudConsent.allow")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(receiver.message)
        }
        .sheet(isPresented: $showsPresets) {
            if let presets {
                PresetSheet(store: presets, onPick: { pick($0, mode: .starters) }, onSend: { send(.preset($0)) })
            }
        }
        .sheet(isPresented: $showsPasteDetails) {
            PasteDetailsSheet(text: model.pastedBlock)
        }
        .task { app.clipboard.check(composerEmpty: model.input.isEmpty) }
        .task {
            guard settings.showKeyboardOnLaunch, !shell.didFocusComposerOnLaunch else { return }
            shell.didFocusComposerOnLaunch = true
            focused.wrappedValue = true
        }
    }

    private func pick(_ preset: PromptPreset, mode: ComposerSuggestionMode) {
        if mode == .clipboard, let kind = app.clipboard.contentKind ?? app.clipboard.offeredKind,
           ComposerSuggestionLogic.actsOnClipboard(preset, kind: kind, tools: model.supportsTools, vision: model.model?.supportsVision == true) {
            quickSend(preset, kind: kind)
            return
        }
        defer { app.clipboard.dismiss() }
        // Reading the clipboard here is the person's own tap. The row itself never reads the text.
        let clipboard = { UIPasteboard.general.string ?? "" }
        guard let action = preset.action else {
            // Focus first, in the tap's own update: the row leaves in the update that fills the field, and a focus
            // request made inside that update (focusTick) is dropped while the tapped button goes away (issue #83).
            if !preset.hasOptions { focused.wrappedValue = true }
            model.choose(preset, mode: mode)
            return
        }
        switch action {
        case .readPhoto:
            shell.presentPaper(images: [])
        case .askPhoto:
            showsPhotos = true
        case .goOffline:
            goOffline()
        case .askClipboard, .summarizeLink:
            model.run(action, skill: preset.skill, clipboardText: clipboard)
        }
    }

    /// The copy's own chip: text or a link goes into the field to edit, an image under it. Reading the clipboard here
    /// is the person's tap; if they refuse the system's paste question, nothing happens and the offer stays.
    private func pasteClipboard(_ kind: ClipboardKind) {
        switch kind {
        case .text, .link:
            guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
            model.input = text
            model.inputAuthorship = .mixed
        case .image:
            guard let data = UIPasteboard.general.image?.pngData() else { return }
            model.attachImages([(data: data, filename: "Clipboard.png")])
        }
        app.clipboard.dismiss()
    }

    private func quickSend(_ preset: PromptPreset, kind: ClipboardKind) {
        switch kind {
        case .text, .link:
            guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
            app.clipboard.dismiss()
            model.quickSend(preset, text: text, deviceLanguage: Locale.current.language.languageCode?.identifier ?? "en")
        case .image:
            guard let data = UIPasteboard.general.image?.pngData() else { return }
            app.clipboard.dismiss()
            if preset.action == .readPhoto { shell.presentPaper(images: [data]) } else { model.quickSend(preset, image: data) }
        }
    }

    private func goOffline() {
        switch OfflineLogic.plan(models: models.models, catalog: app.hub.catalog) {
        case .use(let device):
            model.choose(device)
            deviceNote = OfflineLogic.usingMessage(device)
        case .download(let entry):
            offerDownload = entry
        case .unavailable:
            deviceNote = OfflineLogic.nothingFitsMessage
        }
    }

    private var suggestions: ComposerSuggestions? {
        guard let presets else { return nil }
        return model.suggestions(presets: presets, clipboardKind: app.clipboard.offeredKind, clipboardContent: app.clipboard.contentKind,
                                 isDictating: app.dictation.isActive,
                                 mentionPanelOpen: mentionQuery != nil || showsPluginList || !commandRows.isEmpty)
    }

    private var dictated: Binding<String> {
        Binding(get: { model.input }, set: { model.dictate($0) })
    }

    private var commandState: SlashLogic.State {
        SlashLogic.State(
            supportsTools: model.supportsTools, toolsEnabled: model.toolsEnabled, supportsThinking: model.supportsThinking,
            thinkingEnabled: model.thinkingEnabled, hasContext: model.contextUse != nil, canCompact: model.canCompact,
            isStreaming: model.isStreaming)
    }

    private var commandRows: [MentionItem] {
        guard model.typesCommand, !isChannel else { return [] }
        return SlashLogic.items(for: model.input, state: commandState)
    }

    /// True when the field holds a whole command that the user typed. It is never sent, also when it cannot run now.
    private func runsCommand() -> Bool {
        guard model.typesCommand, !isChannel, let command = SlashLogic.command(in: model.input) else { return false }
        run(command)
        return true
    }

    private func run(_ command: SlashCommand) {
        guard SlashLogic.unavailableReason(command, state: commandState) == nil else { return }
        model.input = command == .mode ? SlashLogic.modePrefix : ""
        // Now, not after the usual wait: New chat takes this chat off the screen, and the command would stay as its draft.
        model.saveDraft()
        switch command {
        case .model: shell.isModelPickerPresented = true
        case .mode: focused.wrappedValue = true
        case .context: model.showsContext = true
        case .compact: model.compactConversation()
        case .voice: perform(.voice)
        case .new: shell.newChat()
        case .chat, .task: model.setToolsEnabled(command == .task)
        case .thinking: model.setThinkingEnabled(!model.thinkingEnabled)
        }
    }

    private var mentionQuery: String? {
        mentionRows.isEmpty ? nil : ComposerMention.query(in: model.input)
    }

    private var isChannel: Bool { model.channel != nil }
    private var mentionPrompt: String { isChannel ? ComposerMention.botPrompt : ComposerMention.prompt }
    private var mentionEmptyText: String { isChannel ? "No bot matches." : "No plugin or file matches." }

    private var mentionRows: [MentionItem] {
        if let channel = model.channel { return channel.mentionItems }
        let modelSource = model.model?.source
        let chosen = Set(model.mentions.map(\.id))
        return ComposerMention.items(
            sources: app.tools.menuSources, files: model.mentionableFiles, presets: presets?.all ?? [],
            isOn: { app.tools.isOn($0, modelSource: modelSource) },
            unavailableReason: model.supportsTools ? nil : ComposerMention.noToolsReason)
            .filter { !chosen.contains($0.id) }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoItems = []
        Task {
            var images: [(data: Data, filename: String)] = []
            for (index, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    images.append((data: data, filename: "Photo \(index + 1).jpg"))
                }
            }
            model.attachImages(images)
        }
    }

    private func openExtract() {
        let file = model.pending.last { $0.kind == .image || $0.kind == .pdf }
        let seed = file.flatMap { file in
            model.attachmentStore.data(for: file).map { ExtractSeed(data: $0, filename: file.filename, isPDF: file.kind == .pdf) }
        }
        shell.presentExtract(seed: seed)
    }

    private var plusMenu: some View {
        Menu {
            Section {
                Button("Photos", systemImage: "photo") { showsPhotos = true }
                    .accessibilityIdentifier("composer.add-photos")
                Button("Camera", systemImage: "camera") { showsCamera = true }
                    .disabled(!AVCameraController.isAvailable)
                    .accessibilityIdentifier("composer.add-camera")
                Button("Files", systemImage: "folder") { showsFiles = true }
                    .accessibilityIdentifier("composer.add-files")
                if model.supportsTools, model.toolsEnabled { ComposerToolsMenu(model: model) }
            }
            Section { moreMenu }
        } label: {
            // A floating control beside the field, so it takes glass like the field: one 48 pt circle, the field's height.
            // Title 2 semibold draws the + about as tall and as heavy as the voice button's glyph; title 3 medium read
            // small and thin next to it (screenshots 46107915397).
            Label("Add", systemImage: "plus")
                .labelStyle(.iconOnly)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
                .glassCircle(diameter: plusSize)
        }
        // The menu lists from the top as written, even though it opens upward from the bottom of the screen.
        .menuOrder(.fixed)
        .accessibilityLabel("Add")
    }

    /// What a message needs less often, one level down so the + menu itself stays four rows.
    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Section {
                if presets != nil {
                    Button("Presets", systemImage: "sparkles") { showsPresets = true }
                        .accessibilityIdentifier("composer.presets")
                }
                if model.supportsTools {
                    Button("Plugins", systemImage: "at") {
                        showsPluginList = true
                        focused.wrappedValue = true
                    }
                    .accessibilityIdentifier("composer.plugins")
                }
            }
            Section {
                Button("Read text", systemImage: "text.viewfinder") { shell.presentPaper(images: []) }
                    .accessibilityIdentifier("composer.read-text")
                Button("Extract fields", systemImage: "doc.text.magnifyingglass") { openExtract() }
                    .accessibilityIdentifier("composer.extract")
                Button("Decide about this", systemImage: "checklist") { shell.decide(about: model.input) }
                    .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("composer.decide")
            }
            MemoryMenu()
        }
        .accessibilityIdentifier("composer.more")
    }

    private var trailingButton: some View {
        let action = ComposerAction.current(isStreaming: model.isStreaming, hasInput: !model.input.isEmpty,
                                            hasAttachments: !model.pending.isEmpty, isDictating: app.dictation.isActive)
        return HStack(spacing: 0) {
            if action == .queue { actionButton(.stop, id: "composer.stop", prominent: false) }
            actionButton(action, id: "composer.action", prominent: true)
        }
    }

    @ViewBuilder
    private func actionButton(_ action: ComposerAction, id: String, prominent: Bool) -> some View {
        let button = Button { perform(action) } label: {
            Label { Text(action.title) } icon: {
                Image(systemName: action.symbol)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: action == .stopDictation)
            }
            .labelStyle(.iconOnly)
            .font(.callout.weight(.semibold))
            // prominent-ok: the label takes Color.accentForeground itself when the button is prominent.
            .foregroundStyle(prominent ? Color.accentForeground : .primary)
        }
        if prominent {
            actionChrome(button.buttonStyle(.borderedProminent), action: action, id: id)
        } else {
            actionChrome(button.buttonStyle(.bordered), action: action, id: id)
        }
    }

    private func actionChrome(_ button: some View, action: ComposerAction, id: String) -> some View {
        button
            .buttonBorderShape(.circle)
            .controlSize(.regular)
            .frame(minWidth: buttonSize, minHeight: buttonSize)
            .contentShape(.circle)
            .disabled((action == .send && !model.canSend) || (action == .queue && !model.canQueue))
            .accessibilityLabel(action.title)
            .accessibilityIdentifier(id)
    }

    private func perform(_ action: ComposerAction) {
        switch action {
        case .stop:
            stopCount += 1
            model.stop()
        case .send: if !runsCommand() { send(.message) }
        case .queue: if !runsCommand() { model.enqueue() }
        case .voice, .stopDictation:
            app.speaker.stop()
            if action == .voice, let offer = app.voice.voiceModeOffer() {
                voiceGate = offer
                return
            }
            app.dictation.toggle(text: dictated, hub: app.voice)
        }
    }
}

/// The composer's taps as one modifier, so the field stack's chain stays short enough to type-check (CI 46064358407).
private struct ComposerHaptics: ViewModifier {
    let isStreaming: Bool
    let stopCount: Int
    let modelChoiceCount: Int
    let errorMessage: String?

    func body(content: Content) -> some View {
        content
            .haptic(.impact(weight: .light), trigger: isStreaming) { _, streaming in streaming }
            .haptic(.impact(weight: .medium), trigger: stopCount)
            .haptic(.selection, trigger: modelChoiceCount)
            .haptic(.error, trigger: errorMessage) { old, new in old == nil && new != nil }
    }
}

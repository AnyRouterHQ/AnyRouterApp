import SwiftData
import SwiftUI

struct ChatScreen: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.modelContext) private var context
    @Environment(ModelRegistry.self) private var registry
    @Environment(AppSettings.self) private var settings
    @Environment(ModelStore.self) private var models
    @Environment(AppState.self) private var app

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var chat: ChatViewModel?
    /// Names this screen to the store of open chats; two iPad windows are two screens.
    @State private var screenID = UUID()
    @State private var showsInstructions = false
    @State private var showsRename = false
    @State private var renameText = ""
    @State private var isShown = false

    /// A bot of a channel or a task asks, and this chat is behind the Tasks tab or the Bots sheet. A dialog of a hidden screen can
    /// go away without a choice, which counts as a no. The question waits in its channel or on the page of its task.
    private var isAskedElsewhere: Bool {
        if !isShown, shell.selectedTab == .tasks { return true }
        return app.toolApprovals.pending?.request.asker != nil && (!isShown || shell.isAgentsPresented)
    }

    var body: some View {
        content
            .toolbar { bar }
            .navigationBarTitleDisplayMode(.inline)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: chat?.messages.isEmpty)
            .task(id: shell.selectedThreadID) {
                prepare()
                applyInbound()
            }
            .onAppear {
                isShown = true
                // A popover presented in the turn its chat appears is dropped.
                if shell.takeChooseModelRequest() { Task { @MainActor in shell.isModelPickerPresented = true } }
            }
            .onDisappear {
                isShown = false
                OpenChatsStore.shared.close(screen: screenID)
            }
            // On a window that already shows the fresh chat the task above does not run again.
            .onChange(of: shell.inbound?.id) { applyInbound() }
            // A chat restored at launch can open before the device models are listed: its waiting run goes on once they are, and
            // Context has a window to measure.
            .onChange(of: models.models.map(\.id)) {
                chat?.resumeWaitingRun()
                chat?.refreshContext()
            }
            // An agent's run that stopped to ask while its chat is open shows its card at once.
            .onChange(of: app.agents.waitingAgentIDs) { chat?.resumeWaitingRun() }
            .toolApprovalDialog(app.toolApprovals) { callID in
                isAskedElsewhere || chat?.messages.last?.toolSteps.contains { $0.call.id == callID } ?? false
            }
            .alert("Rename chat", isPresented: $showsRename) {
                TextField("Title", text: $renameText)
                    .accessibilityIdentifier("chat.rename.field")
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if let thread = chat?.thread { ThreadActions.rename(thread, to: renameText) }
                }
                .accessibilityIdentifier("chat.rename.save")
            }
            .sheet(isPresented: $showsInstructions) {
                ChatInstructionsSheet(current: chat?.chatInstructions, global: settings.systemPrompt) { chat?.setChatInstructions($0) }
            }
    }

    /// Outside `body`, whose chain of modifiers is long for the type checker.
    private var content: some View {
        Group {
            if let chat {
                ChatContent(chat: chat, presets: app.presets,
                            subtitle: HomeLogic.subtitle(for: chat.model),
                            showsDetails: settings.showResponseDetails)
            } else {
                Color.clear
            }
        }
        .background(wash, ignoresSafeAreaEdges: .all)
        .environment(\.bubbleFill, bubbleFill)
    }

    private var wash: Color {
        guard let botColor else { return .clear }
        return ARPalette.wash(botColor)
    }

    private var bubbleFill: Color {
        guard let botColor else { return ARPalette.bubble }
        return ARPalette.bubble(botColor)
    }

    // MARK: - Header

    private var showsNewChat: Bool {
        chat?.messages.contains(where: { $0.role == .user || $0.role == .assistant }) == true
    }

    private var isEverything: Bool { chat?.id == shell.everythingID }

    /// The bot this chat belongs to. Nil in a plain chat, and once the bot is deleted.
    private var bot: AgentInstanceRecord? { chat?.thread?.agentID.flatMap { app.agents.agent($0) } }

    private var botColor: (light: UInt32, dark: UInt32)? { bot.map { app.agents.avatar(of: $0).color.values } }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        let waiting = app.agents.waitingCountWithChannels
        // Beside the iPad's sidebar the system has a button of its own here.
        if sizeClass == .compact {
            ToolbarItem(placement: .topBarLeading) {
                Button { shell.isPanelOpen = true } label: { Label("Channels", systemImage: "line.3.horizontal") }
                    .badge(waiting)
                    .accessibilityValue(waiting == 0 ? "" : ChannelPanelLogic.everythingLine(waiting: waiting))
                    .accessibilityIdentifier("topbar.menu")
            }
        }
        // The principal slot is the whole space between the leading button and the right group. As a leading item the bar
        // sized the head once from its first layout and cut it to "Vi" (operator, device).
        ToolbarItem(placement: .principal) { header.leadingInBar() }
            .sharedBackgroundVisibility(.hidden)
        if showsNewChat, sizeClass != .compact {
            ToolbarItem(placement: .topBarTrailing) { newChatButton }
        }
        ToolbarItem(placement: .topBarTrailing) { modelPill }
    }

    private var newChatButton: some View {
        Button("New chat", systemImage: "square.and.pencil") { shell.newChat() }.accessibilityIdentifier("chat.new")
    }

    private var header: some View {
        let (name, line, place) = head
        return Menu { headerMenu } label: {
            ChatHeaderLabel(
                name: name, line: line, place: bot == nil ? nil : place,
                symbol: bot != nil || isEverything ? "chevron.right" : "chevron.down"
            ) { face }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue([line, bot == nil ? nil : place?.text].compactMap(\.self).joined(separator: ", "))
        .accessibilityHint("Opens the options of this chat")
        .accessibilityIdentifier("chat.more")
    }

    private var head: (name: String, line: String?, place: ChatHeaderLogic.ModelPlace?) {
        let place = (chat?.model?.source).map(ChatHeaderLogic.ModelPlace.init)
        // No tag for the instructions of a bot: every bot's chat has them, they are its goal.
        if let bot { return (bot.name, AgentListLogic.text(app.agents.status(of: bot), now: .now), place) }
        let tag = InstructionsLogic.headerTag(chat: chat?.chatInstructions)
        if isEverything {
            let waiting = app.agents.waitingCountWithChannels
            // Who waits goes first, and the tag takes the place of the plain line.
            let line = waiting > 0 ? ChannelPanelLogic.everythingLine(waiting: waiting)
                : tag == nil ? String(localized: "Knows every channel") : nil
            return (String(localized: "Everything"), [line, tag].compactMap(\.self).joined(separator: " · "), nil)
        }
        let hasReply = chat?.thread?.messages.contains(where: { $0.role == .assistant }) ?? false
        return (ChatHeaderLogic.title(chat?.thread?.title, hasReply: hasReply) ?? String(localized: "New chat"), tag ?? place?.text, nil)
    }

    @ViewBuilder private var face: some View {
        if let bot {
            AgentFace(agent: bot, size: 36)
        } else if isEverything {
            EverythingFace(size: 36)
        } else if let model = chat?.model {
            ModelLogo(brand: ModelBrand.resolve(model), size: 28)
        }
    }

    @ViewBuilder private var headerMenu: some View {
        if let bot {
            Button("Bot Page", systemImage: "info.circle") { shell.openBotPage(bot.id) }.accessibilityIdentifier("chat.bot-page")
        }
        if showsNewChat, sizeClass == .compact { newChatButton }
        if let chat, chat.supportsTools || chat.supportsThinking { ChatModeMenu(chat: chat) }
        if let chat, let use = chat.contextUse {
            let meter = use.fraction.map(CompactionLogic.meter)
            Button { chat.showsContext = true } label: {
                Label("Context", systemImage: meter?.symbol ?? "chart.bar")
                if let meter { Text(meter.text) }
            }
            .accessibilityIdentifier("chat.context")
        }
        if !isEverything {
            Button("Rename", systemImage: "pencil") {
                renameText = chat?.thread?.title ?? ""
                showsRename = true
            }
            .disabled(chat?.thread == nil)
            .accessibilityIdentifier("chat.rename")
        }
        Button("Instructions for this chat", systemImage: "text.badge.star") { showsInstructions = true }
            .accessibilityIdentifier("chat.instructions")
        if settings.useMemory, let chat {
            Toggle(isOn: Binding(get: { chat.memoryOff }, set: { chat.setMemoryOff($0) })) {
                Label("Don't use memory in this chat", systemImage: "brain")
            }
            .accessibilityIdentifier("chat.memoryOff")
        }
    }

    private var modelPill: some View {
        Button { shell.isModelPickerPresented = true } label: {
            HStack(spacing: 4) {
                Text(chat?.model.map(ModelShortLabel.pill) ?? (models.isLoading ? "Loading…" : "Choose model"))
                    .font(.subheadline.weight(.medium))
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(ARPalette.quiet)
            }
            .lineLimit(1)
            // The name of the chat gives way, not the model.
            .fixedSize()
        }
        .accessibilityLabel("Model")
        .accessibilityValue(AccessibilityLogic.modelPillValue(name: chat?.model?.shortName, isLoading: models.isLoading))
        .accessibilityHint("Choose a model")
        .accessibilityIdentifier("chat.model-title")
        // A popover under the pill on iPad. On iPhone and in a compact iPad window the system turns it into the sheet.
        .popover(isPresented: Bindable(shell).isModelPickerPresented, attachmentAnchor: .point(.bottom), arrowEdge: .top) {
            ModelPickerSheet(currentID: chat?.model?.id, showsClose: sizeClass != .regular) { chat?.choose($0) }
                .frame(minWidth: sizeClass == .regular ? 400 : nil, idealWidth: sizeClass == .regular ? 440 : nil,
                       minHeight: sizeClass == .regular ? 520 : nil, idealHeight: sizeClass == .regular ? 640 : nil)
        }
        // A popover has no onDismiss. Opening the hub in this same turn drops the sheet.
        .onChange(of: shell.isModelPickerPresented) { _, shown in
            guard !shown, shell.openHubAfterPicker else { return }
            Task { @MainActor in shell.openHubAfterPickerDismissed() }
        }
    }

    /// Keeps the current model when it already shows the selected thread (a first send creates the thread itself).
    private func prepare() {
        let wanted = shell.selectedThreadID
        if let chat, !chat.isDiscarded, !isEverything || wanted != nil, chat.thread?.id == wanted { return open(chat.id) }
        // Everything is not a new chat, also while nothing is in it.
        open(wanted ?? ChatDraftStore.shared.unsentNewChat(except: OpenChatsStore.shared.shown.union([shell.everythingID])) ?? UUID())
    }

    private func open(_ id: UUID) {
        // A reply that goes on in the chat left here has no screen to read it to the end.
        if let chat, chat.id != id { app.speaker.stop() }
        let next = OpenChatsStore.shared.open(id, on: screenID) {
            if let chat, chat.id == id { return chat }
            return makeChat(shell.selectedThreadID.flatMap(fetchThread), newChatID: id)
        }
        next.onThreadCreated = { [shell] id in shell.selectedThreadID = id }
        chat = next
    }

    private func makeChat(_ thread: ThreadRecord?, newChatID: UUID) -> ChatViewModel {
        // Given to the chat at once: a question that waited for the user goes on as soon as the chat is made.
        let appControl = AppControlEntry.isShown
            ? AppControlAccess(voice: app.voice.settings) { [app] in
                app.tools.isOn(ToolSourceCatalog.device) && app.tools.isBuiltInEnabled(AppControlTool.change)
            } : nil
        let model = ChatViewModel(thread: thread, newChatID: newChatID, context: context, registry: registry,
                                  settings: settings, models: models,
                                  toolHost: { [app] context in
                                      app.tools.makeHost(approver: context.approver ?? app.toolApprovals, context: DemoData.addingApprovalTool(to: context))
                                  },
                                  toolSpecs: { [app] context in
                                      app.tools.makeHost(approver: app.toolApprovals, context: DemoData.addingApprovalTool(to: context))?.specs ?? []
                                  },
                                  approver: app.toolApprovals,
                                  isOnline: { [app] in app.network.isOnline },
                                  skipsToolsOffline: { [app] in app.tools.skipsOffline($0) },
                                  connectTools: { [app] in app.tools.connect($0) },
                                  webSearch: PreSearcher(
                                      isOn: { [app] in app.tools.canPreSearch(modelSource: $0) },
                                      search: { [app] query, context in
                                          await app.tools.preSearch(query: query, approver: app.toolApprovals, context: context)
                                      }),
                                  drafts: .shared,
                                  agents: app.agents,
                                  appControl: appControl)
        // "Read replies aloud" reads the end of a reply from here, also when a queued message starts the next one at once.
        model.onReplyEnded = { [app] id, text in
            guard app.voice.settings.readRepliesAloud else { return }
            app.speaker.follow(messageID: id, text: text, isFinal: true, hub: app.voice)
        }
        model.generatesTitles = true
        model.embedder = OnDeviceEmbedder.shared
        model.subagentsEnabled = { [app] in app.tools.isBuiltInEnabled(SubagentLogic.toolName) }
        model.toolRouter = { [app] question, names in
            guard app.account.state.isSignedIn else { return nil }
            guard let headline = await app.decisions.pickTool(question: question, names: names) else { return nil }
            return ToolSidecar.apply(headline: headline, to: names)
        }
        model.extractor = AppleMemoryExtractor()
        Task { _ = await OnDeviceEmbedder.shared.prepare() }
        if DemoData.attachesSampleFile, thread == nil, model.pending.isEmpty { model.attachFiles([DemoData.sampleAttachmentURL()]) }
        return model
    }

    /// An outside request lands in a fresh chat only. While the old thread is still showing, the task above applies
    /// it once `prepare()` has swapped the chat.
    private func applyInbound() {
        guard chat?.thread == nil, chat != nil, !isEverything, let request = shell.takeInbound() else { return }
        // What the user wrote in the new chat stays there as its draft; the request gets a new chat of its own.
        if chat?.hasDraft == true, InboundChatLogic.bringsContent(request) { open(UUID()) }
        chat?.start(request, preset: request.presetID.flatMap { app.presets.preset(id: $0) })
        if !request.readsTextFrom.isEmpty { shell.presentPaper(images: PaperLogic.images(from: request.readsTextFrom)) }
    }

    private func fetchThread(_ id: UUID) -> ThreadRecord? {
        var descriptor = FetchDescriptor<ThreadRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

private struct ChatContent: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var chat: ChatViewModel
    let presets: PresetStore
    let subtitle: String
    let showsDetails: Bool
    @FocusState private var composerFocused: Bool
    @State private var tip: String?
    @State private var showsCloudNotice = false

    private var bot: AgentInstanceRecord? { chat.thread?.agentID.flatMap { app.agents.agent($0) } }

    var body: some View {
        Group {
            if chat.messages.isEmpty {
                // A chat whose bot is deleted starts like any other.
                if let bot { BotHelloView(agentID: bot.id) } else { emptyState }
            } else {
                ChatMessageList(chat: chat, showsDetails: showsDetails, isTyping: composerFocused,
                                endTyping: { composerFocused = false }, onFailureAction: handle)
                    .id(chat.id)
            }
        }
        // The composer floats on glass over the list. As a bar (not a plain inset) it also gets the system's scroll
        // edge effect, so messages blur and fade beneath it like they do under the top bar.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                PendingApprovalBar(reply: chat.messages.last)
                Composer(model: chat, hasModel: chat.model != nil, presets: presets, botName: bot?.name, focused: $composerFocused)
            }
        }
        .refreshesMemory(app.memory, activity: chat.memoryActivity)
        .environment(chat)
        .prewarmsOnFocus(composerFocused, chat: chat)
        .onChange(of: chat.isStreaming) { _, streaming in
            if streaming { app.speaker.stop() }
            shell.isReplyStreaming = streaming
            followReply()
        }
        .background { ReplyWatcher(message: chat.messages.last) { followReply() } }
        .onAppear { shell.isReplyStreaming = chat.isStreaming }
        // Leaving the chat mid-stream (for another tab) must not leave the flag set: it would keep ResumeLogic from starting a new chat.
        .onDisappear {
            app.speaker.stop()
            shell.isReplyStreaming = false
        }
        // The channels come in over the keyboard's place, and their own search needs it.
        .onChange(of: shell.isPanelOpen) { _, isOpen in if isOpen { composerFocused = false } }
        .confirmationDialog(EscalationLogic.noticeTitle, isPresented: $showsCloudNotice, titleVisibility: .visible) {
            if let cloud = chat.escalationModel {
                Button(EscalationLogic.confirmTitle(for: cloud)) { chat.askCloudModel() }
                    .accessibilityIdentifier("reply.askCloud.confirm")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(EscalationLogic.noticeMessage)
        }
        .sheet(item: $chat.presetNeedingChoices) { preset in
            PresetOptionsSheet(preset: preset, message: chat.input) { selection, message in
                chat.finishChoices(preset, selection: selection, message: message)
            }
        }
        .sheet(isPresented: $chat.showsContext) { ContextSheet(chat: chat) }
    }

    private func followReply() {
        guard chat.isStreaming, app.voice.settings.readRepliesAloud, let last = chat.messages.last, last.role == .assistant else { return }
        app.speaker.follow(messageID: last.id, text: last.content, isFinal: false, hub: app.voice)
    }

    /// Only once every list is in, so a launch does not flash the start buttons at someone whose cloud list still loads.
    /// A channel's chat never has a model of its own.
    private var needsStart: Bool { chat.channel == nil && chat.model == nil && models.hasLoaded }

    /// With the keyboard up and the @ list open there is little room above the composer. The greeting then gives way
    /// (first the logo, then all of it) instead of pushing the composer under the keyboard.
    private var emptyState: some View {
        ViewThatFits(in: .vertical) {
            homeGreeting(showsLogo: true)
            homeGreeting(showsLogo: false)
            // At the largest text sizes the greeting goes before the only way to get a model does.
            if needsStart { HomeStart { chat.showError($0) } }
            VStack {
                Spacer()
                Text(HomeLogic.greeting)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("home.greeting")
                Spacer()
            }
            Color.clear
        }
        .readableWidth()
        .haptic(.selection, trigger: tip)
    }

    private func homeGreeting(showsLogo: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer()
            if showsLogo { ARLogoMark(size: 56) }
            Button { tip = HomeTips.next(after: tip ?? subtitle) } label: {
                Text(HomeLogic.greeting)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityLabel(HomeLogic.greeting)
            .accessibilityValue(tip ?? subtitle)
            .accessibilityHint("Shows a tip")
            .accessibilityIdentifier("home.greeting")
            // The model is named once, in the pill of the bar; this line says where the reply runs and shows no second logo.
            Text(tip ?? subtitle)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tip)
                .accessibilityIdentifier("home.subtitle")
            if needsStart { HomeStart { chat.showError($0) } }
            Spacer()
        }
    }

    private func handle(_ action: ReplyFailure.Action) {
        switch action {
        case .retry: chat.regenerate()
        case .chooseModel: shell.isModelPickerPresented = true
        case .shortenChat: chat.compactConversation()
        case .askCloudModel: showsCloudNotice = true
        // The only reason to open Settings from a reply is a model on this device that did not load.
        case .openSettings: shell.presentSettings(destination: .localModels)
        case .signIn:
            Task {
                do { try await app.account.signIn(mode: .signIn) } catch { chat.showError(error.localizedDescription) }
            }
        }
    }
}

#Preview("Chat") {
    let container = try! ModelContainer.anyRouter(inMemory: true)
    let state = AppState()
    return ChatScreen()
        .environment(ShellModel())
        .environment(state.registry)
        .environment(state.settings)
        .environment(state.models)
        .environment(state)
        .modelContainer(container)
}

private extension View {
    /// Apple's on-device model loads for the next turn while the person types. A modifier of its own, so the chat body
    /// stays small enough for the type checker.
    func prewarmsOnFocus(_ focused: Bool, chat: ChatViewModel) -> some View {
        onChange(of: focused) { _, isFocused in
            if isFocused { chat.composerFocused() }
        }
    }
}

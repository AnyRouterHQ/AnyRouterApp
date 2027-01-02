import SwiftUI

/// The messages of one chat. It reads no reply text itself: while a reply is written, only that reply's row is redrawn,
/// so the rows above keep their layout and a selection in them.
struct ChatMessageList: View {
    let chat: ChatViewModel
    let showsDetails: Bool
    /// The message field has the focus.
    let isTyping: Bool
    let endTyping: () -> Void
    let onFailureAction: (ReplyFailure.Action) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var following = true
    @State private var atBottom = true
    @State private var lastWordsShown = true
    @State private var visibleHeight: CGFloat = 0
    @State private var questionHeight: CGFloat = 0
    /// The sent question that holds the top of the view (D27) until the reader scrolls. Layout after the send (the new rows,
    /// the keyboard going down, the reply growing) moves the content under it, so the list scrolls back to it each time.
    @State private var anchoredQuestion: UUID?
    /// The oldest message that is laid out. Fixed by its ID, so a new message does not push an old one out at the top.
    @State private var firstShown: UUID?
    @State private var showsEarlierButton = false
    /// The row that stays where it was on screen while older messages are added above it, until the reader scrolls.
    @State private var heldRow: HeldRow?
    @State private var place = ListPlace()
    /// Decision D27's numbers, shown on the chat for ScrollJumpTests with `-ARAnchorProbe YES` only. Three anchor fixes
    /// were guesses without them (verify-ui 46154947700, 46160490847, 46166828054).
    private static let probesAnchor = UserDefaults.standard.bool(forKey: "ARAnchorProbe")
    @State private var probeGeometry = AnchorProbeGeometry()
    @State private var probeLastRow: CGFloat = 0
    @State private var probeEvents: [String] = []

    private func settle(_ proxy: ScrollViewProxy, _ event: ScrollFollow.Event, _ lastQuestionID: UUID?) {
        switch ScrollFollow.settle(after: event, lastQuestionID: lastQuestionID) {
        case .question(let id):
            probe("question")
            following = false
            anchoredQuestion = id
            heldRow = nil
            // A send puts the keyboard down, so the question and its reply get the whole view (manager, 2026-11-28). A send
            // adds the question and the empty reply together, so the event is a change of messages, not "last is a question".
            if case .messagesChanged = event { endTyping() }
            // Often a no-op: the rows are not laid out yet in this update (verify-ui 46150715558). The content size and
            // visible height changes that follow scroll to the anchored question again.
            proxy.scrollTo(id, anchor: .top)
        case .bottom:
            probe("bottom")
            following = true
            anchoredQuestion = nil
            heldRow = nil
            proxy.scrollTo("bottom", anchor: .bottom)
        case .stay:
            probe("stay")
        }
    }

    private var earlierButton: some View {
        Button("Earlier messages") { showEarlier() }
            .font(.footnote)
            .buttonStyle(.borderless)
            .accessibilityIdentifier("chat.earlier")
            .onScrollVisibilityChange(threshold: 0.1) { visible in
                showsEarlierButton = visible
                if EarlierMessages.loadsByItself(buttonVisible: visible, phase: place.phase, following: following) {
                    showEarlier()
                }
            }
    }

    private func showEarlier() {
        let ids = chat.messages.map(\.id)
        let start = EarlierMessages.start(from: firstShown, in: ids)
        guard start > 0 else { return }
        following = false
        anchoredQuestion = nil
        heldRow = HeldRow(id: ids[start], gap: place.firstRow - place.offset.top)
        firstShown = ids[EarlierMessages.pageBefore(start)]
    }

    /// After this update: the card is not laid out yet.
    private func show(_ compaction: Compaction, _ proxy: ScrollViewProxy) {
        following = false
        anchoredQuestion = nil
        heldRow = nil
        Task { proxy.scrollTo("compacted-\(compaction.id)", anchor: .center) }
    }

    private func pinFirstShown() {
        guard firstShown == nil else { return }
        let ids = chat.messages.map(\.id)
        guard !ids.isEmpty else { return }
        firstShown = ids[EarlierMessages.start(from: nil, in: ids)]
    }

    /// In a view of its own with its animation, outside `body`, whose modifier chain is long for the type checker.
    private func jumpButton(_ proxy: ScrollViewProxy) -> some View {
        let isShown = ScrollFollow.showsJumpButton(following: following, atBottom: atBottom, lastWordsShown: lastWordsShown)
        return ZStack {
            if isShown {
                Button {
                    following = true
                    anchoredQuestion = nil
                    heldRow = nil
                    let animates = ScrollFollow.animatesJump(
                        toEnd: place.offset.toEnd, visible: visibleHeight, reduceMotion: reduceMotion)
                    withAnimation(animates ? .smooth : nil) { proxy.scrollTo("bottom", anchor: .bottom) }
                } label: {
                    Label("Jump to latest", systemImage: "arrow.down").labelStyle(.iconOnly)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityIdentifier("jump-to-latest")
                .padding(.bottom, 8)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isShown)
    }

    private func probe(_ event: String) {
        guard Self.probesAnchor else { return }
        probeEvents = Array((probeEvents + [event]).suffix(10))
    }

    var body: some View {
        let messages = chat.messages
        let lastID = messages.last?.id
        // From all the messages: a change of model shows against the reply before it, also when that one is not laid out.
        // In a channel every bot has its own model, so a change says nothing.
        let events = chat.channel == nil ? ChatEvents.make(messages: messages, compactions: chat.compactions) : ChatEvents()
        let start = EarlierMessages.start(from: firstShown, in: messages.map(\.id))
        let shown = messages[start...]
        let firstID = shown.first?.id
        let lastQuestionID = shown.last(where: { $0.role == .user })?.id
        let rowSpacing: CGFloat = 20
        let listPadding: CGFloat = 12
        let lastIsQuestion = messages.last?.role == .user
        let lastMinHeight = ScrollFollow.lastRowMinHeight(
            visible: visibleHeight, question: lastID == lastQuestionID ? nil : questionHeight,
            spacing: rowSpacing, trailing: rowSpacing + 1 + listPadding)
        // ScrollViewReader, not a ScrollPosition binding: the binding is written on every scroll frame, which
        // re-evaluates the whole list (the perf baseline showed the scroll CPU more than doubling).
        return ScrollViewReader { proxy in
        ScrollView {
            // A VStack, not a LazyVStack. The lazy stack placed rows it had not laid out at estimated heights: on a short
            // chat those estimates never settled, so after a swipe the list laid itself out without end (ShortChatTests),
            // and scrollTo("bottom") landed short of the end, the last row not even laid out (ScrollEndTests). Bisect runs
            // 46113949078 to 46129022686 cleared every other suspect, plain Text rows included.
            // Every row it holds is laid out, so it holds the newest messages first (EarlierMessages).
            VStack(spacing: rowSpacing) {
                if start > 0 { earlierButton }
                ForEach(shown) { message in
                    ForEach(events.before[message.id] ?? []) { ChatEventRow(event: $0, chat: chat) }
                    let row = MessageRow(
                        message: message,
                        // Live in any window: a second iPad window on this chat shows the reply as streaming, not as stopped.
                        isStreamingThis: LiveReplies.shared.ids.contains(message.id),
                        showsRegenerate: message.id == lastID && chat.canRegenerate,
                        onRegenerate: { chat.regenerate() },
                        showsDetails: showsDetails,
                        loadingModelName: message.id == lastID ? chat.loadingModelName : nil,
                        statusNote: message.id == lastID ? chat.statusNote : nil,
                        onFailureAction: onFailureAction,
                        canAskCloud: message.id == lastID && chat.escalationModel != nil,
                        addressee: message.addresseeID.flatMap { chat.channel?.store.botName($0) }
                    )
                    .modifier(ChannelMessageParts(channel: chat.channel, message: message))
                    .modifier(TaskMessageParts(message: message))
                    .modifier(RowMarks(place: message.id == firstID ? place : nil,
                                       heldGap: message.id == heldRow?.id ? heldRow?.gap : nil))
                    // The last turn is at least one view tall, so a new question can settle at the top (decision D27).
                    if message.id == lastID {
                        VStack(spacing: 0) {
                            VStack(spacing: rowSpacing) {
                                row
                                // Inside that height: below it, the notice would be a screen away from a short last reply.
                                CompactionNotice(chat: chat)
                            }
                            Color.clear.frame(height: 1).onScrollVisibilityChange { lastWordsShown = $0 }
                        }
                            .frame(minHeight: lastMinHeight, alignment: .top)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                if Self.probesAnchor { probeLastRow = $0 }
                            }
                    } else if message.id == lastQuestionID {
                        row.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { questionHeight = $0 }
                    } else {
                        row
                    }
                    // The id is what `show` scrolls to.
                    ForEach(events.after[message.id] ?? []) { ChatEventRow(event: $0, chat: chat).id($0.id) }
                }
                if let note = chat.compactionNote {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityIdentifier("compaction-note")
                }
                if let note = chat.offlineToolNote {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityIdentifier("offline-tool-note")
                }
                Color.clear.frame(height: 1).id("bottom")
                    .onScrollVisibilityChange { atBottom = $0 }
            }
            // A container of its own, so the UI tests can measure the column.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat.content")
            .padding(.vertical, listPadding)
            .coordinateSpace(.named("chat.column"))
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        // Hard under the top bar, so reply text does not read through the plain title. A soft edge left faded text
        // legible behind the title and the bar buttons (screenshots 46191650965); a line cut at the edge is normal
        // scrolling under an opaque bar (manager).
        // The bottom keeps the system's soft edge: the hard one drew a line across the screen above the follow-up chips
        // (operator, device, 2026-12-03).
        .scrollEdgeEffectStyle(.hard, for: .top)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        // While following, rows that finish their layout late (lazy rows, photos) keep the end on screen; after a send the
        // question stays put instead (screenshots 46014514092 opened the reply-parts thread above its end without this).
        .defaultScrollAnchor(following ? .bottom : nil, for: .sizeChanges)
        // The container is already the height between the bars (container plus insets is the window, verify-ui
        // 46188122456); without the keyboard, so the last row is long enough before the keyboard goes down.
        .onScrollGeometryChange(for: CGSize.self) { $0.containerSize } action: { old, size in
            probe("vh\(Int(size.height))\(anchoredQuestion == nil ? "" : "a")")
            visibleHeight = ScrollFollow.keyboardFreeHeight(
                current: visibleHeight, old: old, new: size, isTyping: isTyping)
            if let anchoredQuestion { proxy.scrollTo(anchoredQuestion, anchor: .top) }
        }
        .onScrollGeometryChange(for: AnchorProbeGeometry.self) { geometry in
            AnchorProbeGeometry(container: geometry.containerSize.height, top: geometry.contentInsets.top,
                                bottom: geometry.contentInsets.bottom, content: geometry.contentSize.height,
                                offset: geometry.contentOffset.y)
        } action: { _, geometry in
            if Self.probesAnchor { probeGeometry = geometry }
        }
        .onScrollGeometryChange(for: ListOffset.self) { geometry in
            let top = geometry.contentOffset.y + geometry.contentInsets.top
            return ListOffset(top: top, toEnd: geometry.contentSize.height - top - geometry.containerSize.height)
        } action: { _, offset in
            place.offset = offset
        }
        // Rows that finish their layout late (photo and file cards, text views) grew the end of the chat after it opened,
        // so the "Reply parts" thread opened about 250 pt short of its end (lane B, screenshots 46075429647). While
        // following, any growth of the content keeps the end on screen.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { old, new in
            if let anchoredQuestion {
                probe("cs\(Int(new - old))")
                proxy.scrollTo(anchoredQuestion, anchor: .top)
            } else if heldRow != nil {
                proxy.scrollTo("held-top", anchor: .top)
            } else if following, new > old {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        .onScrollPhaseChange { old, new in
            probe("\(old)>\(new)")
            place.phase = new
            if new == .tracking || new == .interacting {
                anchoredQuestion = nil
                heldRow = nil
            }
            let follows = ScrollFollow.following(from: old, to: new, atBottom: atBottom, was: following)
            following = follows
            if EarlierMessages.loadsByItself(buttonVisible: showsEarlierButton, phase: new, following: follows) { showEarlier() }
        }
        .onAppear { pinFirstShown() }
        .onChange(of: messages.count) {
            pinFirstShown()
            settle(proxy, .messagesChanged(isStreaming: chat.isStreaming, lastIsQuestion: lastIsQuestion), lastQuestionID)
        }
        .onChange(of: chat.isStreaming) { _, streaming in
            settle(proxy, streaming ? .streamStarted : .streamEnded, lastQuestionID)
        }
        .background {
            ReplyWatcher(message: messages.last) { if following { proxy.scrollTo("bottom", anchor: .bottom) } }
            CompactionWatcher(chat: chat) { show($0, proxy) }
        }
        .overlay(alignment: .bottom) {
            jumpButton(proxy)
        }
        .overlay(alignment: .leading) {
            if Self.probesAnchor {
                Text(probeGeometry.text(visible: visibleHeight, question: questionHeight, minHeight: lastMinHeight,
                                        lastRow: probeLastRow)
                     + "; anchored \(anchoredQuestion != nil); following \(following); events \(probeEvents.joined(separator: ","))")
                    .font(.caption2.monospacedDigit())
                    .padding(4)
                    .background(.background)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("chat.anchor-probe")
            }
        }
        }
    }
}

private struct HeldRow: Equatable {
    let id: UUID
    /// How far below the top of the view the row was.
    let gap: CGFloat
}

private struct ListOffset: Equatable {
    /// What the top of the view shows, measured in the column.
    var top: CGFloat = 0
    /// How much of the chat is below the view.
    var toEnd: CGFloat = 0
}

/// Where the list is. A plain class: it changes on every scroll frame, and nothing is redrawn for it.
@MainActor
private final class ListPlace {
    var offset = ListOffset()
    /// The first row's top, measured in the column.
    var firstRow: CGFloat = 0
    var phase: ScrollPhase = .idle
}

/// Two marks that take no room: one tells where the first row is, one is what the list scrolls to so that a held row stays.
private struct RowMarks: ViewModifier {
    /// Set on the first row only.
    let place: ListPlace?
    let heldGap: CGFloat?

    func body(content: Content) -> some View {
        content
            .background(alignment: .top) {
                if let place {
                    Color.clear.frame(height: 1)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("chat.column")).minY } action: { place.firstRow = $0 }
                }
            }
            .background(alignment: .top) {
                // As far above the row as the row was below the top of the view.
                if let heldGap {
                    Color.clear.frame(height: 1)
                        .alignmentGuide(.top) { _ in heldGap }
                        .id("held-top")
                }
            }
    }
}

/// Notices that a reply grew, in a view of its own: the text it reads redraws this empty view, not its parent.
struct ReplyWatcher: View {
    let message: MessageRecord?
    let onGrowth: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: message?.content.utf8.count) { onGrowth() }
            .onChange(of: message?.toolTraceData) { onGrowth() }
    }
}

private struct AnchorProbeGeometry: Equatable {
    var container: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    var content: CGFloat = 0
    var offset: CGFloat = 0

    func text(visible: CGFloat, question: CGFloat, minHeight: CGFloat, lastRow: CGFloat) -> String {
        func n(_ value: CGFloat) -> Int { Int(value.rounded()) }
        return "visible \(n(visible)) (container \(n(container)), insets \(n(top)) and \(n(bottom))); "
            + "question \(n(question)); min \(n(minHeight)); last row \(n(lastRow)); content \(n(content)); "
            + "offset \(n(offset))"
    }
}

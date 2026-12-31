import SwiftData
import SwiftUI

/// The top-left menu of the compact root, in the shape of a proactive agent app's channel panel:
/// everything, channels, bots, apps, and the account at the bottom.
struct RootMenu: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Query(sort: \ThreadRecord.updatedAt, order: .reverse) private var threads: [ThreadRecord]
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // Everything is the latest chat, not one endless thread; with no chat yet it is a new one.
                    Button {
                        if let latest = ThreadListLogic.latestChat(from: threads) {
                            shell.isMenuPresented = false
                            shell.selectedTab = .chats
                            shell.select(threadID: latest.id)
                        } else {
                            shell.newChat()
                        }
                    } label: {
                        Label("Everything", systemImage: ShellSymbol.everything)
                    }
                    .accessibilityHint("Ask anything, any model. Opens your latest chat.")
                    .accessibilityIdentifier("menu.everything")
                    Button { shell.newChat() } label: { Label("New chat", systemImage: "square.and.pencil") }
                        .accessibilityIdentifier("menu.new-chat")
                }
                if ChannelsEntry.isShown, !app.agents.channels.isEmpty {
                    Section("Channels") {
                        ForEach(app.agents.channels) { channel in
                            Button { shell.closeMenuThen { shell.openAgents([.channel(channel.id)]) } } label: {
                                Label(channel.name, systemImage: ChannelFormLogic.symbol)
                            }
                            .accessibilityIdentifier("menu.channel.\(channel.id)")
                        }
                    }
                }
                Section("Chats") {
                    ForEach(ThreadListLogic.menuChats(from: threads)) { thread in
                        Button {
                            shell.isMenuPresented = false
                            shell.selectedTab = .chats
                            shell.select(threadID: thread.id)
                        } label: {
                            Text(thread.title).lineLimit(1)
                        }
                        .accessibilityIdentifier("menu.chat.\(thread.id)")
                    }
                    Button {
                        shell.isMenuPresented = false
                        shell.selectedTab = .chats
                        shell.isChatOpen = false
                    } label: {
                        Label("All chats and archive", systemImage: ShellSymbol.chat)
                    }
                    .accessibilityIdentifier("menu.chats")
                }
                Section("Your work") {
                    if AgentsEntry.isShown {
                        Button { shell.closeMenuThen { shell.openAgents([]) } } label: {
                            Label("Bots", systemImage: ShellSymbol.bots)
                        }
                        .badge(app.agents.waitingCountWithChannels)
                        .accessibilityValue(app.agents.waitingCountWithChannels == 0 ? "" : "\(app.agents.waitingCountWithChannels) waiting for you")
                        .contextMenu { quickList }
                        .accessibilityActions { quickList }
                        .accessibilityIdentifier("menu.bots")
                    }
                    if AgentsEntry.isShown {
                        Button {
                            shell.isMenuPresented = false
                            shell.selectedTab = .tasks
                        } label: {
                            Label("Tasks", systemImage: ShellSymbol.tasks)
                        }
                        .badge(app.agents.tasksThatNeedTheUser)
                        .accessibilityIdentifier("menu.tasks")
                    }
                    Button {
                        shell.isMenuPresented = false
                        shell.selectedTab = .make
                    } label: {
                        Label("Make", systemImage: ShellSymbol.make)
                    }
                    .accessibilityIdentifier("menu.make")
                    Button { shell.closeMenuThen { shell.open(.apps) } } label: { Label("Apps", systemImage: ShellSymbol.apps) }
                        .accessibilityIdentifier("menu.apps")
                    Button {
                        shell.isMenuPresented = false
                        shell.selectedTab = .search
                    } label: {
                        Label("Search", systemImage: ShellSymbol.search)
                    }
                    .accessibilityIdentifier("menu.search")
                }
                Section {
                    Button { shell.closeMenuThen { shell.presentSettings() } } label: {
                        if let summary = app.account.state.isSignedIn ? app.account.summary : nil {
                            AccountHeader(summary: summary, subtitle: summary.usageLine)
                        } else {
                            Label("Settings", systemImage: ShellSymbol.settings)
                        }
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("menu.settings")
                }
            }
            .navigationTitle("AnyRouter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { shell.isMenuPresented = false } }
            }
        }
        .failureAlert($failure)
    }

    /// Press and hold Bots for the quick list of bots, then slide to one and let go. A tap still opens the tab.
    private var quickList: some View {
        BotQuickListButtons(
            entries: app.agents.quickList,
            open: { id in shell.closeMenuThen { shell.openChat(of: id, in: app, failure: $failure) } },
            create: { shell.closeMenuThen { shell.requestNewBot() } })
    }
}

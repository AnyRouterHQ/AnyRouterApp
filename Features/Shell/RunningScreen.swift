import SwiftUI
import UIKit

/// What runs for the user, and where: bots, computers and the models on this device.
struct RunningScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @Environment(ModelStore.self) private var models
    @State private var failure: String?

    /// "iPhone" or "iPad".
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            List {
                if AgentsEntry.isShown { bots(now: timeline.date) }
                Section {
                    Text("None linked").foregroundStyle(ARPalette.quiet)
                } header: {
                    Text("Your computers")
                } footer: {
                    // The design lists them here. Nothing in the app or on AnyRouter links one yet.
                    Text("Linking a Mac or PC is not available yet.")
                }
                Section("This \(device)") { onDevice }
            }
            .readableList()
            .accessibilityIdentifier("running.list")
        }
        .navigationTitle("Running")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if AgentsEntry.isShown {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Bot", systemImage: "plus") { shell.requestNewBot() }.accessibilityIdentifier("running.new")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if AgentsEntry.isShown, !app.agents.agents.isEmpty {
                TaskAddBar(bots: app.agents.agents, prompt: "Start something", failure: $failure)
            }
        }
        .failureAlert($failure)
    }

    private func bots(now: Date) -> some View {
        let agents = Dictionary(app.agents.agents.map { ($0.id, $0) }) { first, _ in first }
        return Section {
            ForEach(AgentListLogic.sorted(app.agents.agents.map { app.agents.row(for: $0, now: now) })) { row in
                if let agent = agents[row.id] {
                    Button { shell.openChat(of: row.id, in: app, failure: $failure) } label: {
                        ChannelRow(
                            name: row.name, line: AgentListLogic.text(row.status, now: now), needsYou: row.status.asksForAttention
                        ) {
                            AgentFace(agent: agent, size: 40, isStill: row.status != .running).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the chat")
                    .accessibilityIdentifier("running.bot.\(row.id)")
                }
            }
            if agents.isEmpty {
                Button("New Bot", systemImage: "plus") { shell.requestNewBot() }.accessibilityIdentifier("running.empty.new")
            }
        } header: {
            Text("Bots on this \(device)")
        } footer: {
            // Where they run while the app is closed is not decided (PLAN.md, Open questions), so the page does not promise it.
            Text("Bots work while AnyRouter is open, and when iOS gives it time in the background. They do not run while your \(device) is off.")
        }
    }

    private var onDevice: some View {
        let ready = RunningLogic.readyHere(models.models)
        return Button { shell.presentSettings(destination: .localModels) } label: {
            ChannelRow(name: RunningLogic.modelsTitle(ready: ready), line: RunningLogic.modelsLine(ready: ready)) {
                Image(systemName: device == "iPad" ? "ipad" : "iphone").imageScale(.large).accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens On-Device Models")
        .accessibilityIdentifier("running.models")
    }
}

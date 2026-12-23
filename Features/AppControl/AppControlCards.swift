import SwiftUI
import UIKit

/// What a reply changed in the app, asks to change, or offers to open. The words come from the app's table, never from a model.
struct AppControlCards: View {
    let reply: MessageRecord
    let steps: [ToolStep]
    let isStreaming: Bool
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell: ShellModel?
    /// Nil where no chat of the user is on the screen, such as in a channel, whose replies change nothing.
    @Environment(ChatViewModel.self) private var chat: ChatViewModel?
    @Environment(\.openURL) private var openURL

    private var asking: ToolApprovalRequest? {
        guard let request = app.toolApprovals.pending?.request, request.change != nil, steps.contains(where: { $0.call.id == request.call.id })
        else { return nil }
        return request
    }

    var body: some View {
        if let chat {
            let store = AppSettingStore(chat: chat, voice: app.voice.settings)
            let trace = reply.appControl
            ForEach(trace.changes.filter { AppChangeLogic.isShown($0, isStreaming: isStreaming) }) { record in
                AppChangeDoneCard(record: record, store: store, reply: reply) { open(AppPageRow(screen: record.setting.screen, bot: record.bot)) }
            }
            ForEach(trace.pages) { row in AppPageCard(row: row) { open(row) } }
            if let asking, let change = asking.change {
                AppChangeAskCard(card: AppChangeLogic.card(for: change), botName: asking.botName) { app.toolApprovals.resolveCurrent($0) }
            }
        }
    }

    private func open(_ row: AppPageRow) {
        switch row.screen {
        case .chatModel: shell?.isModelPickerPresented = true
        case .bots: shell?.openAgents([])
        case .bot: if let bot = row.bot { shell?.openBotPage(bot.value) }
        case .iosSettings: if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        default: shell?.presentSettings(closeSidebar: true, destination: row.screen.destination)
        }
    }
}

private struct AppChangeAskCard: View {
    let card: AppChangeCard
    let botName: String?
    let answer: (ToolDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(card.title).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let botName {
                Text("“\(ToolApprovalPrompt.plainName(botName))” asks.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(card.rows) { row in
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.label).font(.footnote).foregroundStyle(.secondary)
                    Text(row.line).font(.subheadline)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.spoken)
            }
            ForEach(card.notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
            // Large controls keep the 44 pt hit area; they wrap to a column when one row does not fit (large text).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            .controlSize(.large)
        }
        .appCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-change.ask")
    }

    @ViewBuilder private var buttons: some View {
        Button(card.no, role: .cancel) { answer(.deny) }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("app-change.ask.no")
        Button { answer(.allowOnce) } label: { Text(card.yes).prominentLabel() }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("app-change.ask.yes")
    }
}

private struct AppChangeDoneCard: View {
    let record: AppChangeRecord
    let store: AppSettingStore
    let reply: MessageRecord
    let open: () -> Void

    var body: some View {
        let current = store.current(record)
        let state = AppChangeLogic.state(of: record, current: current)
        VStack(alignment: .leading, spacing: 8) {
            // The control goes under the words when they do not fit beside it (large text).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    words(state)
                    Spacer(minLength: 0)
                    if state == .done { control }
                }
                VStack(alignment: .leading, spacing: 8) {
                    words(state)
                    if state == .done { control }
                }
            }
            let canUndo = AppChangeLogic.canUndo(record, current: current)
            if canUndo || record.setting.hasPage, state != .declined {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        if canUndo { undoButton }
                        Spacer(minLength: 0)
                        if record.setting.hasPage { pageButton }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if canUndo { undoButton }
                        if record.setting.hasPage { pageButton }
                    }
                }
                .controlSize(.large)
            }
        }
        .appCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-change.\(record.setting.rawValue)")
    }

    private func words(_ state: AppChangeState) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(AppChangeLogic.title(of: record)).font(.subheadline.weight(.semibold))
                Text(AppChangeLogic.detail(of: record, state)).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol(state)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("app-change.words")
    }

    private func symbol(_ state: AppChangeState) -> String {
        switch state {
        case .done, .changedSince: AppChangeLogic.symbol(of: record)
        case .undone: "arrow.uturn.backward"
        case .declined: "xmark"
        }
    }

    private var undoButton: some View {
        Button("Undo") { store.undo(record.id, in: reply) }
            .buttonStyle(.bordered)
            .accessibilityLabel("Undo \(AppChangeLogic.title(of: record))")
            .accessibilityIdentifier("app-change.undo")
    }

    private var pageButton: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Text(record.setting.screen.title)
                Image(systemName: "chevron.right").imageScale(.small)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Open \(record.setting.screen.title)")
        .accessibilityIdentifier("app-change.page")
    }

    /// The setting itself, so the user can go on from what the reply chose.
    @ViewBuilder private var control: some View {
        let title = AppChangeLogic.title(of: record)
        switch record.setting {
        case .theme, .replyFont, .chatTools:
            Picker(title, selection: value) {
                ForEach(store.options(for: record.setting), id: \.value) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        case .textSize:
            Stepper(title, value: step, in: ReplyText.steps).labelsHidden()
        case .readAloud, .responseDetails:
            Toggle(title, isOn: isOn).labelsHidden()
        default: EmptyView()
        }
    }

    private func move(to option: AppSettingOption) { store.move(record.id, to: option, in: reply) }

    private var value: Binding<String> {
        Binding(
            get: { record.new.value },
            set: { new in if let option = store.options(for: record.setting).first(where: { $0.value == new }) { move(to: option) } })
    }

    private var step: Binding<Int> {
        Binding(get: { store.chat.settings.replyTextStep }, set: { move(to: AppSettingLogic.textSize(step: $0)) })
    }

    private var isOn: Binding<Bool> {
        Binding(get: { record.new == AppSettingLogic.on }, set: { move(to: AppSettingLogic.isOn($0)) })
    }
}

private struct AppPageCard: View {
    let row: AppPageRow
    let open: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                words
                Spacer(minLength: 0)
                button
            }
            VStack(alignment: .leading, spacing: 8) {
                words
                button
            }
        }
        .appCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-page.\(row.screen.rawValue)")
    }

    private var words: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(AppChangeLogic.pageTitle(row)).font(.subheadline.weight(.semibold))
                if let place = AppChangeLogic.pageSubtitle(row) { Text(place).font(.footnote).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: row.screen.symbol).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        Button("Open", action: open)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityLabel("Open \(row.bot?.title ?? row.screen.title)")
            .accessibilityIdentifier("app-page.open")
    }
}

private extension View {
    func appCard() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

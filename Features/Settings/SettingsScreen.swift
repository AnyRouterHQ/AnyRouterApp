import SwiftData
import SwiftUI

struct SettingsScreen: View {
    /// The sheet has a close button; the Settings tab does not.
    var showsClose = true

    @Environment(\.dismiss) private var dismiss
    @Environment(ShellModel.self) private var shell
    @Environment(ModelStore.self) private var models
    @State private var path: [SettingsDestination] = []
    @State private var showsDefaultModel = false

    var body: some View {
        NavigationStack(path: $path) {
            SettingsList(chooseDefaultModel: { showsDefaultModel = true })
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(showsClose ? .inline : .large)
                .toolbar {
                    if showsClose {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { dismiss() }
                        }
                    }
                }
                .navigationDestination(for: SettingsDestination.self) { destination in
                    SettingsDestinationView(destination: destination)
                }
        }
        .sheet(isPresented: $showsDefaultModel, onDismiss: browseModelsIfAsked) {
            ModelPickerSheet(currentID: models.selected?.id) { models.select($0) }
        }
        .onAppear(perform: openRequestedDestination)
        .onChange(of: shell.settingsDestination) { openRequestedDestination() }
    }

    /// The Settings tab stays alive between visits, so a request made while it is up is read here too.
    private func openRequestedDestination() {
        guard let destination = shell.settingsDestination else { return }
        shell.settingsDestination = nil
        path = [destination]
    }

    /// Browse models in the picker leads to the page here, not to the hub sheet over Settings.
    private func browseModelsIfAsked() {
        guard shell.openHubAfterPicker else { return }
        shell.openHubAfterPicker = false
        path = [.localModels]
    }
}

private struct SettingsList: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(AppSettings.self) private var settings
    let chooseDefaultModel: () -> Void

    var body: some View {
        List {
            Section { AccountCard() }
            ForEach(SettingsDestination.Group.allCases, id: \.self) { group in
                Section {
                    if group == .models { defaultModelRow }
                    ForEach(group.destinations, id: \.self) { destination in
                        SettingsRow(destination: destination, subtitle: subtitle(for: destination))
                    }
                    if group == .look { hapticsRow }
                } footer: {
                    if group == .models, let note = models.defaultNote { Text(note) }
                }
            }
        }
        .formSwitches()
    }

    private var defaultModelRow: some View {
        Button(action: chooseDefaultModel) {
            ListRow("Default Model", subtitle: models.selected?.shortName ?? "None") {
                SettingsIcon(glyph: .symbol("cpu"), color: .indigo)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("settings.default-model")
    }

    private var hapticsRow: some View {
        Toggle(isOn: Bindable(settings).haptics) {
            ListRow("Haptics") { SettingsIcon(glyph: .symbol("iphone.radiowaves.left.and.right"), color: .pink) }
        }
        .accessibilityIdentifier("settings.haptics")
    }

    private func subtitle(for destination: SettingsDestination) -> String? {
        switch destination {
        case .localModels:
            let storage = LocalModelsLogic.storage(installed: LocalModelsLogic.installed(in: app.hub))
            return SettingsLogic.localModelsSubtitle(installedCount: storage.modelCount, usedBytes: storage.usedBytes)
        case .anyRouterModels:
            return SettingsLogic.anyRouterModelsSubtitle(starredCount: models.cloudPrefs.starredCount(in: models.models))
        default:
            return nil
        }
    }
}

/// The row that opens a page of Settings, on the root and on its Chat and About pages.
struct SettingsRow: View {
    let destination: SettingsDestination
    var subtitle: String?

    var body: some View {
        NavigationLink(value: destination) {
            ListRow(destination.title, subtitle: subtitle) {
                SettingsIcon(glyph: destination.glyph, color: destination.tileColor)
            }
        }
        .accessibilityIdentifier("settings.\(destination)")
    }
}

struct SettingsDestinationView: View {
    let destination: SettingsDestination

    var body: some View {
        Group {
            switch destination {
            case .account: AccountScreen()
            case .localModels: LocalModelsScreen()
            case .anyRouterModels: AnyRouterModelsScreen()
            case .chat: ChatSettings()
            case .responseCustomization: ResponseCustomizationSettings()
            case .presets: PresetsSettingsView()
            case .integrations: IntegrationsSettingsView()
            case .chatBehavior: ChatBehaviorSettings()
            case .memory: MemorySettings()
            case .skills: SkillsSettings()
            case .shortcuts: ShortcutsSettings()
            case .theme: ThemeSettings()
            case .about: AboutSettings()
            case .diagnostics: DiagnosticsSettings()
            case .privacy: PrivacySettings()
            case .terms: LegalPage(kind: .terms)
            case .licenses: LicensesSheet()
            }
        }
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

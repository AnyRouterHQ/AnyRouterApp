import SwiftData
import SwiftUI

struct SettingsScreen: View {
    /// The sheet has a close button; the Settings tab does not.
    var showsClose = true

    @Environment(\.dismiss) private var dismiss
    @Environment(ShellModel.self) private var shell
    @State private var path: [SettingsDestination] = []

    var body: some View {
        NavigationStack(path: $path) {
            SettingsList()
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
        .onAppear(perform: openRequestedDestination)
        .onChange(of: shell.settingsDestination) { openRequestedDestination() }
    }

    /// The Settings tab stays alive between visits, so a request made while it is up is read here too.
    private func openRequestedDestination() {
        guard let destination = shell.settingsDestination else { return }
        shell.settingsDestination = nil
        path = [destination]
    }
}

private struct SettingsList: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    var body: some View {
        List {
            Section { AccountCard() }
            ForEach(SettingsDestination.Group.allCases, id: \.self) { group in
                Section {
                    ForEach(group.destinations, id: \.self) { destination in
                        NavigationLink(value: destination) {
                            ListRow(destination.title, subtitle: subtitle(for: destination)) {
                                SettingsIcon(glyph: destination.glyph, color: destination.tileColor)
                            }
                        }
                    }
                } header: {
                    Text(group.title)
                } footer: {
                    if group == .models, let note = models.defaultNote { Text(note) }
                }
            }
        }
    }

    private func subtitle(for destination: SettingsDestination) -> String? {
        switch destination {
        case .localModels:
            let storage = LocalModelsLogic.storage(installed: LocalModelsLogic.installed(in: app.hub))
            return SettingsLogic.localModelsSubtitle(installedCount: storage.modelCount, usedBytes: storage.usedBytes)
        case .anyRouterModels:
            let selected = models.selected
            return SettingsLogic.anyRouterModelsSubtitle(
                defaultName: selected?.source == .anyrouter ? selected?.shortName : nil,
                starredCount: models.cloudPrefs.starredCount(in: models.models))
        default:
            return nil
        }
    }
}

struct SettingsDestinationView: View {
    let destination: SettingsDestination

    var body: some View {
        Group {
            switch destination {
            case .localModels: LocalModelsScreen()
            case .anyRouterModels: AnyRouterModelsScreen()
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

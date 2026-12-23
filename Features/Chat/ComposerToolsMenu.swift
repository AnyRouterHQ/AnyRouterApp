import SwiftUI

/// The tools a chat in Task mode has, a submenu per group. Chat mode uses none of them.
struct ComposerToolsMenu: View {
    @Bindable var model: ChatViewModel
    @Environment(AppState.self) private var app

    var body: some View {
        let groups = app.tools.menuGroups(for: model.model?.source)
        Menu {
            ForEach(groups) { group in
                Menu {
                    ForEach(group.sources) { entry in sourceSection(entry, titled: group.sources.count > 1) }
                } label: {
                    Label { Text(group.title) } icon: { ToolSourceIcon(icon: group.icon) }
                    Text(ToolMenuLogic.countText(group.onCount))
                }
                .accessibilityIdentifier("composer.tool-group.\(group.id)")
            }
        } label: {
            Label("Tools", systemImage: "wrench.and.screwdriver")
            Text(ToolMenuLogic.summary(groups: groups))
        }
        .accessibilityIdentifier("composer.tools")
    }

    private func sourceSection(_ entry: ToolMenuSource, titled: Bool) -> some View {
        let registry = app.tools
        let title = OfflineLogic.sourceTitle(ToolMenuLogic.switchTitle(entry.source),
                                             needsNetwork: entry.source.id != ToolSourceCatalog.device.id,
                                             isOffline: app.network.isOffline)
        return Section {
            // The root's GreenSwitchStyle forces a switch, which a menu cannot draw: each toggle came out as a titled row
            // and two blank checkmark rows. The automatic style is the menu's own checkmark row.
            Toggle(title, isOn: Binding(get: { entry.isOn }, set: { registry.setSource(entry.source, on: $0) }))
                .toggleStyle(.automatic)
                .accessibilityIdentifier("composer.tool-source.\(entry.id)")
            ForEach(entry.tools) { tool in
                Toggle(tool.title, isOn: Binding(get: { tool.isOn }, set: { registry.setTool(tool.id, on: $0) }))
                    .toggleStyle(.automatic)
                    .disabled(!entry.isOn)
                    .accessibilityIdentifier("composer.tool.\(tool.id)")
            }
        } header: {
            if titled { Text(entry.source.title) }
        }
    }
}

extension ToolRegistry {
    func menuGroups(for source: ModelSource?) -> [ToolMenuGroup] {
        ToolMenuLogic.groups(sources: menuSources, tools: tools) { isOn($0, modelSource: source) }
    }
}

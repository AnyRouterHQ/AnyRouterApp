import Foundation

struct ToolMenuItem: Identifiable, Equatable {
    var id: String
    var title: String
    var isOn: Bool
}

struct ToolMenuSource: Identifiable, Equatable {
    var source: ToolSource
    var isOn: Bool
    var tools: [ToolMenuItem]

    var id: String { source.id }
    var onCount: Int { isOn ? tools.filter(\.isOn).count : 0 }
}

struct ToolMenuGroup: Identifiable, Equatable {
    var id: String
    var title: String
    var icon: ToolSource.Icon
    var sources: [ToolMenuSource]

    var onCount: Int { sources.reduce(0) { $0 + $1.onCount } }
}

enum ToolMenuLogic {
    static func groups(sources: [ToolSource], tools: [RegisteredTool], isOn: (ToolSource) -> Bool) -> [ToolMenuGroup] {
        var groups: [ToolMenuGroup] = []
        for source in sources {
            let entry = ToolMenuSource(
                source: source, isOn: isOn(source),
                tools: tools.filter { belongs($0, to: source) }.map { ToolMenuItem(id: $0.id, title: $0.title, isOn: $0.enabled) })
            let anyRouter = ToolSourceCatalog.anyRouter
            let inAnyRouter = source.group == .web || source.group == .anyRouter
            let key = inAnyRouter ? anyRouter.id : source.id
            if let index = groups.firstIndex(where: { $0.id == key }) {
                if source.id == anyRouter.id { groups[index].sources.insert(entry, at: 0) } else { groups[index].sources.append(entry) }
            } else {
                groups.append(ToolMenuGroup(
                    id: key, title: inAnyRouter ? anyRouter.title : source.title,
                    icon: inAnyRouter ? anyRouter.icon : source.icon, sources: [entry]))
            }
        }
        return groups
    }

    /// Built-in tools are the device's, except `web_search`, which runs on AnyRouter. MCP tools go with their server.
    static func belongs(_ tool: RegisteredTool, to source: ToolSource) -> Bool {
        switch tool.source {
        case .builtIn:
            let owner = tool.name == WebSearchBinding.name ? ToolSourceCatalog.anyRouter.id : ToolSourceCatalog.device.id
            return source.id == owner
        case .mcp(let serverID, _):
            return source.server?.id == serverID
        }
    }

    /// The title of a source's own switch. The device's source is named by a place, which does not fit in front of "tools".
    static func switchTitle(_ source: ToolSource) -> String {
        source.id == ToolSourceCatalog.device.id ? "Use tools on this device" : "Use \(source.title) tools"
    }

    static func countText(_ count: Int) -> String { "\(count) on" }

    static func summary(chatOn: Bool, groups: [ToolMenuGroup]) -> String {
        chatOn ? countText(groups.reduce(0) { $0 + $1.onCount }) : "Off"
    }
}

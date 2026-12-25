import Foundation

struct ReplyFooter: Equatable {
    enum Action: Hashable, Sendable { case share, readAloud, regenerate, details, report }

    struct Source: Equatable, Identifiable, Sendable {
        let title: String
        let host: String
        let url: URL
        /// The site's own icon. Never a favicon service: asking one would tell a third party which sites were used.
        let faviconURL: URL
        let id: String

        init?(title: String, link: String) {
            guard let url = URL(string: link), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let rawHost = url.host(), !rawHost.isEmpty,
                  let icon = URL(string: "https://\(rawHost)/favicon.ico")
            else { return nil }
            let lowered = rawHost.lowercased()
            let host = lowered.hasPrefix("www.") ? String(lowered.dropFirst(4)) : lowered
            let path = url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
            self.title = title.isEmpty ? host : title
            self.host = host
            self.url = url
            self.faviconURL = icon
            self.id = host + path + (url.query.map { "?" + $0 } ?? "")
        }
    }

    /// What the More menu holds, in order. Copy is not here: it has its own button.
    var menu: [Action]
    /// The model that wrote the reply, on top of the menu.
    var model: String?
    var sources: [Source]
    var details: ReplyDetails?

    static let maxFavicons = 3

    var faviconSources: [Source] {
        var seen = Set<String>()
        return Array(sources.filter { seen.insert($0.host).inserted }.prefix(Self.maxFavicons))
    }

    var sourcesLabel: String? {
        switch sources.count {
        case 0: nil
        case 1: "1 source"
        default: "\(sources.count) sources"
        }
    }

    static func make(
        content: String, isStreaming: Bool, showsRegenerate: Bool, showsDetails: Bool,
        requestedName: String?, requestedID: String?, metadata: ResponseMetadata?, steps: [ToolStep],
        reasoningMs: Int? = nil
    ) -> ReplyFooter? {
        guard !isStreaming, !content.isEmpty else { return nil }
        let name = displayName(requestedName: requestedName, requestedID: requestedID, metadata: metadata)
        let label = name.map(ModelShortLabel.make).flatMap { $0.isEmpty ? nil : $0 }
        let all = ReplyDetails.make(
            requestedName: requestedName, requestedID: requestedID, metadata: metadata, steps: steps, reasoningMs: reasoningMs)
        let details = showsDetails && !all.isEmpty ? all : nil
        var menu: [Action] = [.share, .readAloud]
        if showsRegenerate { menu.append(.regenerate) }
        if details != nil { menu.append(.details) }
        menu.append(.report)
        return ReplyFooter(menu: menu, model: label, sources: ReplySources.extract(from: steps), details: details)
    }

    static func displayName(requestedName: String?, requestedID: String?, metadata: ResponseMetadata?) -> String? {
        if let served = metadata?.servedModelName { return served }
        if let requestedName { return requestedName }
        if let id = metadata?.servedModelID { return ResponseFormat.prettyName(id) }
        if let requestedID { return ResponseFormat.prettyName(requestedID) }
        return nil
    }
}

enum ReplySources {
    static func extract(from steps: [ToolStep]) -> [ReplyFooter.Source] {
        var seen = Set<String>()
        var found: [ReplyFooter.Source] = []
        for step in steps.flatMap(flattened) {
            guard let result = step.result, !result.isError else { continue }
            for source in sources(of: step.call, result: result) where seen.insert(source.id).inserted {
                found.append(source)
            }
        }
        return found
    }

    static func flattened(_ step: ToolStep) -> [ToolStep] {
        if let children = step.children { return [step] + children.flatMap(flattened) }
        return [step]
    }

    private static func sources(of call: ToolCall, result: ToolResult) -> [ReplyFooter.Source] {
        let name = call.name.lowercased()
        if name.contains("search") {
            return WebGrounding.parse(result.text).compactMap { ReplyFooter.Source(title: $0.title, link: $0.url) }
        }
        if let look = ToolLook.named(name), look.device?.kind == .page, let key = look.argument?.key,
            let link = argument(key, of: call), let page = ReplyFooter.Source(title: "", link: link) {
            return [page]
        }
        return []
    }

    private static func argument(_ key: String, of call: ToolCall) -> String? {
        let object = try? JSONSerialization.jsonObject(with: Data(call.argumentsJSON.utf8)) as? [String: Any]
        return object?[key] as? String
    }
}

struct ReplyDetails: Equatable {
    struct Row: Equatable {
        let label: String
        let value: String
    }

    struct Section: Equatable {
        let title: String
        let rows: [Row]
    }

    var sections: [Section]

    var isEmpty: Bool { sections.isEmpty }

    var copyAllText: String {
        sections.map { section in
            ([section.title] + section.rows.map { "\($0.label): \($0.value)" }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    static func make(
        requestedName: String?, requestedID: String?, metadata: ResponseMetadata?, steps: [ToolStep], reasoningMs: Int?
    ) -> ReplyDetails {
        let model = [
            row("Name", ResponseFormat.title(requestedName: requestedName, requestedID: requestedID, metadata: metadata)
                ?? ReplyFooter.displayName(requestedName: requestedName, requestedID: requestedID, metadata: metadata)),
            row("ID", metadata?.servedModelID ?? requestedID),
            row("Engine", requestedID.flatMap(engine)),
            row("Provider", metadata?.provider),
        ]
        let speed = [
            row("First token", metadata?.ttftMs.map(ResponseFormat.seconds)),
            row("Speed", metadata?.tokensPerSecond.map(ResponseFormat.speed)),
            row("Total time", metadata?.totalMs.map(ResponseFormat.seconds)),
            row("Upstream latency", metadata?.upstreamLatencyMs.map(ResponseFormat.seconds)),
            row("Thinking time", reasoningMs.map(ResponseFormat.seconds)),
        ]
        let tokens = [
            row("Input", metadata?.promptTokens.map(String.init)),
            row("Output", metadata?.completionTokens.map(String.init)),
            row("Cached", metadata?.cachedTokens.map(String.init)),
            row("Cache write", metadata?.cacheWriteTokens.map(String.init)),
            row("Subagent input", metadata?.subagentPromptTokens.map(String.init)),
            row("Subagent output", metadata?.subagentCompletionTokens.map(String.init)),
            row("Cost", metadata?.costUSD.map(PriceFormat.cost)),
        ]
        let calls = steps.flatMap(ReplySources.flattened)
        let agent: [Row] = calls.isEmpty
            ? [] : [Row(label: "Tool calls", value: String(calls.count))] + calls.map {
                Row(label: $0.call.name, value: callOutcome($0.result))
            }
        let debug = [row("Request ID", metadata?.requestID)]
        let all = [
            Section(title: "Model", rows: model.compactMap { $0 }),
            Section(title: "Speed", rows: speed.compactMap { $0 }),
            Section(title: "Tokens and cost", rows: tokens.compactMap { $0 }),
            Section(title: "Agent", rows: agent),
            Section(title: "Context debug", rows: debug.compactMap { $0 }),
        ]
        return ReplyDetails(sections: all.filter { !$0.rows.isEmpty })
    }

    private static func row(_ label: String, _ value: String?) -> Row? {
        value.map { Row(label: label, value: $0) }
    }

    private static func engine(_ id: String) -> String? {
        if id == ApplePCCLogic.modelID { return ApplePCCLogic.place }
        return switch id.split(separator: "/").first {
        case "apple": "Apple, on device"
        case "gguf": "llama.cpp, on device"
        case "mlx": "MLX, on device"
        case "anyrouter": "AnyRouter cloud"
        default: nil
        }
    }

    private static func callOutcome(_ result: ToolResult?) -> String {
        guard let result else { return "No result" }
        if result.isError && result.text == ToolResult.deniedText { return "Denied" }
        let status = result.isError ? "Failed" : "Done"
        let bytes = result.text.utf8.count
        return bytes == 0 ? status : "\(status) · \(ResponseFormat.size(bytes))"
    }
}

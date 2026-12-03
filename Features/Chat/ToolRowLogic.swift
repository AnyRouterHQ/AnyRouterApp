import Foundation

enum ToolRowLogic {
    static let cancelledText = "Cancelled"
    static let unfinishedText = "This may not have finished. Check, then try again."
    static let maxResultCharacters = 2_000
    private static let link = try! NSRegularExpression(pattern: #"https?://[^\s)\]>"']+"#)

    static func status(of step: ToolStep) -> TraceStatus {
        guard let result = step.result else { return .running }
        if !result.isError { return .done }
        if result.text == ToolResult.deniedText { return .denied }
        return result.text == cancelledText ? .cancelled : .failed
    }

    static let maxTitleArgument = 60

    static func title(for step: ToolStep) -> String {
        let running = status(of: step) == .running
        return sentence(for: step, phrase: displayPhrase(for: step.call, sourceID: step.sourceID, running: running) + cost(of: step))
    }

    /// The same sentence in the words the model's tool digest has always used, without cost. Its bytes are part of every
    /// later request (agent v2 U10), so new row wording goes into a `ToolLook` without a `device`: giving a tool a
    /// `device` look changes the digest of every stored turn that used it.
    static func digestTitle(for step: ToolStep) -> String {
        sentence(for: step, phrase: digestPhrase(for: step.call, running: status(of: step) == .running))
    }

    private static func sentence(for step: ToolStep, phrase: String) -> String {
        switch status(of: step) {
        case .running, .awaitingApproval, .done: return phrase
        case .failed: return phrase + (step.result?.text == unfinishedText ? " may not have finished" : " failed")
        case .denied: return phrase + " not allowed"
        case .cancelled: return phrase + " cancelled"
        }
    }

    private static func cost(of step: ToolStep) -> String {
        step.result?.costUSD.flatMap { $0 > 0 ? " \u{00B7} " + PriceFormat.cost($0) : nil } ?? ""
    }

    private static func digestPhrase(for call: ToolCall, running: Bool) -> String {
        if let look = ToolLook.named(call.name), look.device != nil {
            return phrase(look, arguments: arguments(of: call), running: running, url: shortURL)
        }
        if call.name.lowercased().contains("search") { return running ? "Searching the web" : "Searched the web" }
        return "\(running ? "Using" : "Used") \(call.name)"
    }

    private static func displayPhrase(for call: ToolCall, sourceID: String?, running: Bool) -> String {
        let args = arguments(of: call)
        func say(_ now: String, _ done: String) -> String { running ? now : done }
        let lowered = call.name.lowercased()
        if lowered == "memory" {
            switch text("action", in: args) {
            case "search": return say("Searching your memories", "Searched your memories")
            case "add": return say("Saving a memory", "Saved a memory")
            case "remove": return say("Forgetting a memory", "Forgot a memory")
            default: break
            }
        }
        if let look = ToolLook.named(lowered) {
            return phrase(look, arguments: args, running: running) { address in
                postAuthor(address).map { "a post by @\($0)" } ?? displayURL(address)
            }
        }
        if lowered.contains("search") {
            let verb = say("Searching", "Searched")
            return text("query", in: args).map { "\(verb) the web for “\(truncated($0))”" } ?? "\(verb) the web"
        }
        if lowered.contains("scrape") { return say("Scraping a page", "Scraped a page") }
        return say("Using ", "Used ") + humanized(call.name, sourceID: sourceID)
    }

    /// `url` turns a link argument into the object; the digest and the row word links differently.
    private static func phrase(_ look: ToolLook, arguments args: [String: Any], running: Bool, url: (String) -> String?) -> String {
        let verb = running ? look.running : look.done
        guard let argument = look.argument, let value = text(argument.key, in: args) else { return "\(verb) \(look.object)" }
        switch argument.shape {
        case .text: return "\(verb) \(truncated(value))"
        case .named(let words): return "\(verb) \(words) \(truncated(value))"
        case .url: return "\(verb) \(url(value) ?? look.object)"
        case .topic: return "\(verb) \(look.object) for “\(truncated(value))”"
        }
    }

    private static func humanized(_ toolName: String, sourceID: String?) -> String {
        var words = toolName.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { $0.lowercased() }
        var servers = Set(ToolSourceCatalog.publicSources.map { $0.id.lowercased() })
        servers.insert("firecrawl")
        if let sourceID { servers.insert(sourceID.lowercased()) }
        if words.count > 1, let first = words.first, servers.contains(first) { words.removeFirst() }
        if words.count > 1, let last = words.last, servers.contains(last) { words.removeLast() }
        return words.isEmpty ? toolName : words.joined(separator: " ")
    }

    private static func postAuthor(_ text: String) -> String? {
        guard let url = URL(string: text), let host = url.host()?.lowercased() else { return nil }
        let hosts = ["x.com", "twitter.com"]
        guard hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 3, parts[1] == "status", parts[0].count <= 15,
            parts[0].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), parts[0] != "i"
        else { return nil }
        return parts[0]
    }

    static func resultHint(for step: ToolStep) -> String? {
        guard status(of: step) == .done, let text = step.result?.text else { return nil }
        switch ToolLook.named(step.call.name)?.device?.kind {
        case .page?:
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(3)
            guard let title = lines.first(where: { $0.hasPrefix("Title: ") }).map({ $0.dropFirst(7).trimmingCharacters(in: .whitespaces) }),
                !title.isEmpty
            else { return nil }
            let host = lines.first(where: { $0.hasPrefix("URL: ") }).flatMap { URL(string: String($0.dropFirst(5)))?.host() }
            return middleTruncated(host.map { "\($0) · \(title)" } ?? title, limit: 80)
        case .search?:
            let range = NSRange(text.startIndex..., in: text)
            let count = Set(link.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }).count
            return count == 0 ? nil : count == 1 ? "1 result" : "\(count) results"
        case .calculation?:
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty || value.count > 40 || value.contains("\n") ? nil : "= " + value
        default: return nil
        }
    }

    static func displayResult(_ text: String) -> String {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first
        return clipped(first == "{" || first == "[" ? prettyJSON(text) : text)
    }

    private static func pinned(_ toolName: String) -> (source: ToolSource, tool: PinnedTool)? {
        for source in ToolSourceCatalog.publicSources {
            if let tool = source.tools.first(where: { $0.name == toolName }) { return (source, tool) }
        }
        return nil
    }

    static func icon(for toolName: String, sourceID: String? = nil) -> ToolSource.Icon {
        if let sourceID {
            if sourceID == ToolSourceCatalog.anyRouter.id { return ToolSourceCatalog.anyRouter.icon }
            if let source = ToolSourceCatalog.publicSources.first(where: { $0.id == sourceID }) { return source.icon }
            if sourceID != ToolSourceCatalog.device.id { return ToolSourceCatalog.customIcon }
        }
        return pinned(toolName)?.source.icon ?? .symbol(symbol(for: toolName))
    }

    static func displayName(for toolName: String) -> String {
        if let pin = pinned(toolName) { return pin.tool.title }
        if let title = ToolLook.named(toolName)?.device?.title { return title }
        let spaced = toolName.split(whereSeparator: { $0 == "_" || $0 == "-" }).joined(separator: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    static func symbol(for toolName: String) -> String {
        ToolLook.named(toolName)?.device?.symbol ?? ToolSourceCatalog.symbol(forTool: toolName)
    }

    static func summary(for call: ToolCall) -> String? {
        let args = arguments(of: call)
        guard let look = ToolLook.named(call.name), look.device != nil else {
            let firstText = args.keys.sorted().lazy.compactMap { text($0, in: args) }.first
            return firstText.map(truncated)
        }
        guard let argument = look.argument, let value = text(argument.key, in: args) else { return nil }
        if case .url = argument.shape { return displayURL(value) }
        return truncated(value)
    }

    static func exceedsPreview(_ text: String, lines: Int = 6, characters: Int = 400) -> Bool {
        text.count > characters || text.split(separator: "\n", omittingEmptySubsequences: false).count > lines
    }

    private static func arguments(of call: ToolCall) -> [String: Any] {
        guard let data = call.argumentsJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    private static func text(_ key: String, in args: [String: Any]) -> String? {
        guard let value = (args[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
        else { return nil }
        return value
    }

    private static func shortURL(_ text: String) -> String? {
        guard let url = URL(string: text), let host = url.host() else { return nil }
        let path = url.path == "/" ? "" : url.path
        return truncated(host + path)
    }

    private static func displayURL(_ text: String) -> String? {
        guard let url = URL(string: text), let host = url.host() else { return nil }
        let path = url.path == "/" ? "" : url.path
        return middleTruncated(host + path, limit: maxTitleArgument)
    }

    private static func middleTruncated(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = (limit - 1) / 2 + (limit - 1) % 2
        return String(text.prefix(head)) + "…" + String(text.suffix(limit - 1 - head))
    }

    private static func truncated(_ text: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard flat.count > maxTitleArgument else { return flat }
        return String(flat.prefix(maxTitleArgument)).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func prettyJSON(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
            let value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed),
            let pretty = try? JSONSerialization.data(
                withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]),
            let string = String(data: pretty, encoding: .utf8)
        else { return text }
        return string
    }

    static func clipped(_ text: String, limit: Int = maxResultCharacters) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n[Cut at \(limit) characters.]"
    }
}

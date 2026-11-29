import Foundation

/// Titles and text for the tool rows in a message. Pure, so it is easy to test.
enum ToolRowLogic {
    /// Result text of a call that was cut off by Stop.
    static let cancelledText = "Cancelled"
    /// Result text of an approved write or external call that had no result when the app closed (agent design 1.3).
    static let unfinishedText = "This may not have finished. Check, then try again."
    /// Longest result text a row shows.
    static let maxResultCharacters = 2_000
    private static let link = try! NSRegularExpression(pattern: #"https?://[^\s)\]>"']+"#)

    static func status(of step: ToolStep) -> TraceStatus {
        guard let result = step.result else { return .running }
        if !result.isError { return .done }
        if result.text == ToolResult.deniedText { return .denied }
        return result.text == cancelledText ? .cancelled : .failed
    }

    /// Longest query or expression shown in a title.
    static let maxTitleArgument = 60

    /// What the row says, for example "Searched the web for “swift 7”". Failed and cancelled calls say so at the end.
    /// A call that cost credits adds the cost.
    static func title(for step: ToolStep) -> String {
        let running = status(of: step) == .running
        return sentence(for: step, phrase: displayPhrase(for: step.call, sourceID: step.sourceID, running: running) + cost(of: step))
    }

    /// The same sentence in the words the model's tool digest has always used, without cost. Its bytes are part of every
    /// later request (agent v2 U10), so new row wording goes into `displayPhrase`, never here.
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

    /// " · $0.0004" for a call that cost credits (`decide`), else nothing.
    private static func cost(of step: ToolStep) -> String {
        step.result?.costUSD.flatMap { $0 > 0 ? " \u{00B7} " + PriceFormat.cost($0) : nil } ?? ""
    }

    private static func digestPhrase(for call: ToolCall, running: Bool) -> String {
        let args = arguments(of: call)
        func text(_ key: String) -> String? {
            guard let value = (args[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
            else { return nil }
            return value
        }
        let lowered = call.name.lowercased()
        switch lowered {
        case "web_search":
            let verb = running ? "Searching" : "Searched"
            guard let query = text("query") else { return "\(verb) the web" }
            return "\(verb) the web for “\(truncated(query))”"
        case "fetch_url":
            let verb = running ? "Reading" : "Read"
            return "\(verb) \(text("url").flatMap(shortURL) ?? "a page")"
        case "calculator":
            let verb = running ? "Calculating" : "Calculated"
            return text("expression").map { "\(verb) \(truncated($0))" } ?? "\(verb) a result"
        case "current_date_time":
            return running ? "Checking the date and time" : "Checked the date and time"
        case "read_attachment":
            let verb = running ? "Reading" : "Read"
            return "\(verb) \(text("name").map(truncated) ?? "the attachments")"
        case "ocr_image":
            let verb = running ? "Reading text in" : "Read text in"
            return "\(verb) \(text("name").map(truncated) ?? "the photos")"
        default:
            if lowered.contains("search") { return running ? "Searching the web" : "Searched the web" }
            return "\(running ? "Using" : "Used") \(call.name)"
        }
    }

    /// The row's words. The app's own tools and the usual MCP tools get a sentence of their own; the rest share the
    /// digest's words.
    private static func displayPhrase(for call: ToolCall, sourceID: String?, running: Bool) -> String {
        let args = arguments(of: call)
        func text(_ key: String) -> String? {
            guard let value = (args[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
            else { return nil }
            return value
        }
        func say(_ now: String, _ done: String) -> String { running ? now : done }
        let lowered = call.name.lowercased()
        switch lowered {
        case "web_search", "calculator", "current_date_time", "read_attachment", "ocr_image":
            return digestPhrase(for: call, running: running)
        case "fetch_url":
            if let handle = text("url").flatMap(postAuthor) { return say("Reading a post by @\(handle)", "Read a post by @\(handle)") }
            return say("Reading ", "Read ") + (text("url").flatMap(displayURL) ?? "a page")
        case "read_skill":
            guard let name = text("name") else { return say("Reading a skill", "Used a skill") }
            return say("Reading the skill ", "Used the skill ") + truncated(name)
        case "memory":
            switch text("action") {
            case "search": return say("Searching your memories", "Searched your memories")
            case "add": return say("Saving a memory", "Saved a memory")
            case "remove": return say("Forgetting a memory", "Forgot a memory")
            default: return say("Using memory", "Used memory")
            }
        case "notes": return say("Writing a note", "Wrote a note")
        case "search_chats":
            let verb = say("Searching", "Searched")
            return text("query").map { "\(verb) your chats for “\(truncated($0))”" } ?? "\(verb) your chats"
        case "decide": return say("Asking a decision model", "Asked a decision model")
        case "delegate_task": return say("Handing a task to a helper", "Handed a task to a helper")
        case "propose_skill": return say("Proposing a skill", "Proposed a skill")
        case "alarm_set":
            let verb = say("Setting an alarm", "Set an alarm")
            return text("time").map { "\(verb) for \(truncated($0))" } ?? verb
        case "alarm_list": return say("Checking alarms", "Checked alarms")
        case "alarm_cancel": return say("Cancelling an alarm", "Cancelled an alarm")
        default:
            if lowered.contains("search") {
                let verb = say("Searching", "Searched")
                return text("query").map { "\(verb) the web for “\(truncated($0))”" } ?? "\(verb) the web"
            }
            if lowered.contains("scrape") { return say("Scraping a page", "Scraped a page") }
            return say("Using ", "Used ") + humanized(call.name, sourceID: sourceID)
        }
    }

    /// `firecrawl_list_models` as "list models": snake_case spelled out, the server's name dropped from either end.
    private static func humanized(_ toolName: String, sourceID: String?) -> String {
        var words = toolName.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { $0.lowercased() }
        var servers = Set(ToolSourceCatalog.publicSources.map { $0.id.lowercased() })
        servers.insert("firecrawl")
        if let sourceID { servers.insert(sourceID.lowercased()) }
        if words.count > 1, let first = words.first, servers.contains(first) { words.removeFirst() }
        if words.count > 1, let last = words.last, servers.contains(last) { words.removeLast() }
        return words.isEmpty ? toolName : words.joined(separator: " ")
    }

    /// The handle of an x.com or twitter.com status link ("https://x.com/swiftlang/status/1" gives "swiftlang").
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

    /// A short line about what a finished call returned, where the result shows it cheaply and for sure.
    static func resultHint(for step: ToolStep) -> String? {
        guard status(of: step) == .done, let text = step.result?.text else { return nil }
        switch step.call.name.lowercased() {
        case "fetch_url":
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(3)
            guard let title = lines.first(where: { $0.hasPrefix("Title: ") }).map({ $0.dropFirst(7).trimmingCharacters(in: .whitespaces) }),
                !title.isEmpty
            else { return nil }
            let host = lines.first(where: { $0.hasPrefix("URL: ") }).flatMap { URL(string: String($0.dropFirst(5)))?.host() }
            return middleTruncated(host.map { "\($0) · \(title)" } ?? title, limit: 80)
        case "web_search":
            let range = NSRange(text.startIndex..., in: text)
            let count = Set(link.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }).count
            return count == 0 ? nil : count == 1 ? "1 result" : "\(count) results"
        case "calculator":
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty || value.count > 40 || value.contains("\n") ? nil : "= " + value
        default: return nil
        }
    }

    /// A result as the open row shows it: JSON indented, anything else as it came, cut at the limit.
    static func displayResult(_ text: String) -> String {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first
        return clipped(first == "{" || first == "[" ? prettyJSON(text) : text)
    }

    /// The tool the app lists itself (a public web service), with the source it belongs to.
    private static func pinned(_ toolName: String) -> (source: ToolSource, tool: PinnedTool)? {
        for source in ToolSourceCatalog.publicSources {
            if let tool = source.tools.first(where: { $0.name == toolName }) { return (source, tool) }
        }
        return nil
    }

    /// The icon of the tool's source, the same one Settings > Integrations and the @ list show (the Exa logo for
    /// `web_search_exa`). Tools the app does not list get an SF Symbol from `symbol(for:)`.
    /// `sourceID` is the source the tool host named when the call was made: the AnyRouter mark for AnyRouter tools, a
    /// public service's logo, the server icon for a custom server. Without it (replies saved earlier) the tool's name decides.
    static func icon(for toolName: String, sourceID: String? = nil) -> ToolSource.Icon {
        if let sourceID {
            if sourceID == ToolSourceCatalog.anyRouter.id { return ToolSourceCatalog.anyRouter.icon }
            if let source = ToolSourceCatalog.publicSources.first(where: { $0.id == sourceID }) { return source.icon }
            // The app's own tools keep the symbol that says what each one does; any other id is a custom server.
            if sourceID != ToolSourceCatalog.device.id { return ToolSourceCatalog.customIcon }
        }
        return pinned(toolName)?.source.icon ?? .symbol(symbol(for: toolName))
    }

    /// The tool's name as a person reads it: "Web search", "Read page"; a listed tool uses its title; others get
    /// their id spelled out.
    static func displayName(for toolName: String) -> String {
        if let pin = pinned(toolName) { return pin.tool.title }
        switch toolName.lowercased() {
        case "web_search": return "Web search"
        case "fetch_url": return "Read page"
        case "calculator": return "Calculator"
        case "current_date_time": return "Date and time"
        case "read_attachment": return "Attachment"
        case "ocr_image": return "Text in photos"
        default:
            let spaced = toolName.split(whereSeparator: { $0 == "_" || $0 == "-" }).joined(separator: " ")
            return spaced.prefix(1).uppercased() + spaced.dropFirst()
        }
    }

    /// An SF Symbol for a tool without a logo: our own built-ins first, then the words in its name.
    static func symbol(for toolName: String) -> String {
        switch toolName.lowercased() {
        case "web_search": return "magnifyingglass"
        case "fetch_url": return "globe"
        case "calculator": return "plusminus"
        case "current_date_time": return "clock"
        case "read_attachment": return "paperclip"
        case "ocr_image": return "text.viewfinder"
        default: return ToolSourceCatalog.symbol(forTool: toolName)
        }
    }

    /// The call's main argument in a few words: the query, the page, the expression. Nil when there is none to show.
    static func summary(for call: ToolCall) -> String? {
        let args = arguments(of: call)
        func text(_ key: String) -> String? {
            guard let value = (args[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty
            else { return nil }
            return value
        }
        switch call.name.lowercased() {
        case "web_search": return text("query").map(truncated)
        case "fetch_url": return text("url").flatMap(displayURL)
        case "calculator": return text("expression").map(truncated)
        case "read_attachment", "ocr_image": return text("name").map(truncated)
        case "current_date_time": return nil
        default:
            let firstText = args.keys.sorted().lazy.compactMap { text($0) }.first
            return firstText.map(truncated)
        }
    }

    /// A result or argument text is long enough to be cut in the row until the user asks for more.
    static func exceedsPreview(_ text: String, lines: Int = 6, characters: Int = 400) -> Bool {
        text.count > characters || text.split(separator: "\n", omittingEmptySubsequences: false).count > lines
    }

    private static func arguments(of call: ToolCall) -> [String: Any] {
        guard let data = call.argumentsJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    /// Host and path of a URL without scheme or query: `https://example.com/a?b=1` becomes `example.com/a`.
    private static func shortURL(_ text: String) -> String? {
        guard let url = URL(string: text), let host = url.host() else { return nil }
        let path = url.path == "/" ? "" : url.path
        return truncated(host + path)
    }

    /// Host and path like `shortURL`, cut in the middle so the end of a long link stays visible.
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

    /// Indented JSON with sorted keys. Text that is not JSON comes back unchanged.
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

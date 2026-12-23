import Foundation

/// What the model reads before its next answer, by part (design AC-21). All sizes are estimates in tokens.
struct ContextUse: Equatable {
    enum Part: String { case messages, summary, files, tools, memory, instructions }

    struct Share: Equatable, Identifiable {
        let part: Part
        var tokens: Int
        /// Messages, files and results, tools, memories, or instructions of the user.
        var count: Int

        var id: Part { part }
    }

    /// The parts this chat has, in the order they are shown. Their tokens add up to `total`.
    var shares: [Share]
    /// The files and tool results of the chat, with those that were taken out.
    var items: [ContextItem]
    /// Nil when the model does not say its window.
    var window: Int?

    var total: Int { shares.reduce(0) { $0 + $1.tokens } }
    var fraction: Double? { CompactionLogic.contextFraction(used: total, window: window) }
}

/// A file or a tool result that the user can take out of the context.
struct ContextItem: Equatable, Identifiable {
    /// The entries of `ThreadRecord.leftOut` that stand for it. A file also names the results that read it.
    var keys: [String]
    let title: String
    let symbol: String
    var tokens: Int
    let isLeftOut: Bool

    var id: String { keys[0] }
}

@MainActor
enum ContextUseLogic {
    static let takenOutNote = "[The user took this out of the chat.]"

    struct Input {
        /// The messages after the last compaction, whole.
        var messages: [ModelMessage]
        var steps: [UUID: [ToolStep]] = [:]
        var leftOut: Set<String> = []
        var compaction: Compaction?
        /// The app's own rules and its list of skills.
        var rules: [String] = []
        var instructions: String?
        var memory: String?
        var tools: [ToolSpec] = []
        /// Switched off for this chat. Such a part stays in the list, so it can be switched on again.
        var switchedOff: Set<ContextUse.Part> = []
        var sendsImages = false
        var window: Int?
    }

    static func use(_ input: Input) -> ContextUse {
        var messages = 0
        var items: [ContextItem] = []
        for message in input.messages {
            messages += PromptAssembler.perMessageTokens + TokenCountLogic.estimate(message.content)
            for part in message.parts {
                switch part {
                case .text: break
                case .toolCall(let call): messages += TokenCountLogic.estimate(call.argumentsJSON)
                case .attachment(let file):
                    let id = key(of: file)
                    items.append(ContextItem(
                        keys: [id], title: file.filename, symbol: symbol(of: file),
                        tokens: size(of: file, sendsImages: input.sendsImages), isLeftOut: input.leftOut.contains(id)))
                case .toolResult(let result):
                    let tokens = TokenCountLogic.estimate(result.text)
                    guard let step = input.steps[message.id]?.first(where: { $0.id == result.callID }), OutsideText.isRead(by: step) else {
                        messages += tokens
                        continue
                    }
                    let id = key(of: result, in: message.id)
                    if let file = items.firstIndex(where: { reads(step.call, $0.title) }) {
                        items[file].keys.append(id)
                        items[file].tokens += tokens
                    } else {
                        items.append(ContextItem(
                            keys: [id], title: ToolRowLogic.title(for: step), symbol: ToolRowLogic.symbol(for: step.call.name),
                            tokens: tokens, isLeftOut: input.leftOut.contains(id)))
                    }
                }
            }
        }
        let kept = items.filter { !$0.isLeftOut }
        messages += (items.count - kept.count) * TokenCountLogic.estimate(takenOutNote)
        let rules = (input.rules + [input.instructions].compactMap { $0 }).reduce(0) { $0 + TokenCountLogic.estimate($1) }
        let shares = [
            ContextUse.Share(part: .messages, tokens: messages, count: input.messages.count),
            ContextUse.Share(
                part: .summary, tokens: input.compaction.map { TokenCountLogic.estimate(PromptAssembler.summaryNote($0.summary)) } ?? 0,
                count: input.compaction?.droppedCount ?? 0),
            ContextUse.Share(part: .files, tokens: kept.reduce(0) { $0 + $1.tokens }, count: kept.count),
            ContextUse.Share(part: .tools, tokens: input.tools.reduce(0) { $0 + size(of: $1) }, count: input.tools.count),
            ContextUse.Share(
                part: .memory, tokens: input.memory.map(TokenCountLogic.estimate) ?? 0, count: input.memory.map { memories(in: $0) } ?? 0),
            ContextUse.Share(part: .instructions, tokens: rules, count: input.instructions == nil ? 0 : 1),
        ]
        return ContextUse(
            shares: shares.filter { $0.tokens > 0 || input.switchedOff.contains($0.part) || ($0.part == .files && !items.isEmpty) },
            items: items, window: input.window)
    }

    /// The message as the model reads it once `keys` are taken out. A call keeps an answer, which a provider asks for.
    static func leaving(_ keys: Set<String>, outOf message: ModelMessage) -> ModelMessage {
        guard !keys.isEmpty else { return message }
        var copy = message
        let files = message.attachments.filter { keys.contains(key(of: $0)) }
        copy.parts = message.parts.compactMap { part -> ModelMessage.Part? in
            switch part {
            case .text, .toolCall: return part
            case .attachment(let file): return files.contains(file) ? nil : part
            case .toolResult(var result):
                if keys.contains(key(of: result, in: message.id)) { result.text = takenOutNote }
                return .toolResult(result)
            }
        }
        for _ in files { copy.content = [copy.content, takenOutNote].filter { !$0.isEmpty }.joined(separator: "\n\n") }
        return copy
    }

    static func key(of file: ChatAttachment) -> String { file.id.uuidString }

    /// With the message: two replies can use the same call id.
    private static func key(of result: ToolResult, in message: UUID) -> String { "\(message.uuidString)/\(result.callID)" }

    private static func reads(_ call: ToolCall, _ filename: String) -> Bool {
        call.name == "read_attachment"
            && JSONValue.parse(call.argumentsJSON)?["name"]?.string?.caseInsensitiveCompare(filename) == .orderedSame
    }

    private static func size(of file: ChatAttachment, sendsImages: Bool) -> Int {
        if sendsImages, file.kind == .image { return VisionInput.tokensPerImage }
        return TokenCountLogic.estimate(
            AttachmentPrompt.text(for: ModelMessage(role: .user, content: "", attachments: [file]), sendsImages: sendsImages))
    }

    private static func size(of tool: ToolSpec) -> Int {
        TokenCountLogic.estimate(tool.name) + TokenCountLogic.estimate(tool.description) + TokenCountLogic.estimate(tool.schema.json)
    }

    private static func symbol(of file: ChatAttachment) -> String {
        switch file.kind {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .text: "doc.text"
        case .audio: "waveform"
        }
    }

    /// The memories are the lines of the profile under its heading.
    private static func memories(in profile: String) -> Int { profile.split(separator: "\n").count(where: { $0.hasPrefix("- ") }) }

    // MARK: - Words

    static func title(of part: ContextUse.Part) -> String {
        switch part {
        case .messages: "Messages"
        case .summary: "Summary"
        case .files: "Files and pages"
        case .tools: "Tools"
        case .memory: "Memory"
        case .instructions: "Instructions"
        }
    }

    static func detail(of share: ContextUse.Share) -> String {
        func counted(_ one: String, _ many: String) -> String { share.count == 1 ? "1 \(one)" : "\(share.count) \(many)" }
        switch share.part {
        case .messages: return counted("message", "messages")
        case .summary: return CompactionLogic.subtitle(droppedCount: share.count)
        case .files: return share.count == 0 ? "All taken out" : counted("item", "items")
        case .tools: return share.count == 0 ? "Off" : counted("tool", "tools")
        case .memory: return share.count == 0 ? "Off" : counted("memory", "memories")
        case .instructions: return share.count == 0 ? "The app’s" : "The app’s and yours"
        }
    }

    static func heading(_ use: ContextUse) -> String {
        guard let fraction = use.fraction else { return "About \(size(use.total))" }
        return "About \(percent(fraction))% full"
    }

    /// Each part's percent of the window, rounded so that together they give the one in the heading.
    static func sizes(_ use: ContextUse) -> [ContextUse.Part: String] {
        var sizes: [ContextUse.Part: String] = [:]
        var before = 0
        for share in use.shares {
            guard let window = use.window, use.fraction != nil else {
                sizes[share.part] = size(share.tokens)
                continue
            }
            let start = percent(Double(before) / Double(window))
            before += share.tokens
            let own = percent(Double(before) / Double(window)) - start
            sizes[share.part] = Self.share(own, of: share.tokens)
        }
        return sizes
    }

    static func size(of item: ContextItem, window: Int?) -> String {
        guard let fraction = CompactionLogic.contextFraction(used: item.tokens, window: window) else { return size(item.tokens) }
        return share(percent(fraction), of: item.tokens)
    }

    /// What the model's provider asks for reading all of it once. Nil for a model on this device, a free one, and one whose
    /// price is not known.
    static func cost(_ use: ContextUse, pricing: CloudPricing?) -> String? {
        guard let pricing, !pricing.isFree, let input = pricing.input else { return nil }
        return "About \(PriceFormat.cost(input * Decimal(use.total) / 1_000_000)) to send"
    }

    private static func share(_ percent: Int, of tokens: Int) -> String {
        percent == 0 && tokens > 0 ? "Under 1%" : "\(percent)%"
    }

    private static func size(_ tokens: Int) -> String { "\(PriceFormat.compactCount(tokens)) tokens" }

    private static func percent(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }
}

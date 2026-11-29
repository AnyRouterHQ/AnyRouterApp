import Foundation
import Testing
@testable import AnyRouter

/// Tool calls for models that only write text: how each family is asked, how its calls are read back, and the loop that
/// runs them. The chat templates differ, so each format has its own cases.
struct LocalToolParserTests {
    private func run(_ format: LocalToolFormat?, _ chunks: [String]) -> (shown: String, end: LocalToolParser.Finished) {
        var parser = LocalToolParser(format: format)
        var shown = ""
        for chunk in chunks { shown += parser.feed(chunk) }
        return (shown, parser.finish())
    }

    private func chars(_ text: String) -> [String] { text.map(String.init) }

    private func args(_ call: ParsedToolCall) -> JSONValue? { JSONValue.parse(call.argumentsJSON) }

    // MARK: Qwen

    @Test func qwenCallsAreReadWhateverTheChunking() {
        let text = #"Let me check.<tool_call>{"name": "web_search_exa", "arguments": {"query": "swift 7"}}</tool_call>"#
        for chunks in [[text], chars(text), [String(text.prefix(20)), String(text.dropFirst(20))]] {
            let result = run(.qwen, chunks)
            #expect(result.shown == "Let me check.")
            #expect(result.end.text.isEmpty)
            #expect(result.end.calls.map(\.name) == ["web_search_exa"])
            #expect(args(result.end.calls[0])?["query"]?.string == "swift 7")
        }
    }

    @Test func aMarkerThatNeverCompletesIsShownAsText() {
        let result = run(.qwen, ["Use the <tool", " plain words."])
        #expect(result.shown + result.end.text == "Use the <tool plain words.")
        #expect(result.end.calls.isEmpty)
    }

    @Test func qwenReadsSeveralCallsAndStringArgumentsAndAMissingCloseTag() {
        let text = """
        <tool_call>
        {"name": "calculator", "arguments": "{\\"expression\\": \\"2+2\\"}"}
        </tool_call>
        <tool_call>
        {"name": "current_date_time", "parameters": {}}
        """
        let result = run(.qwen, [text])
        #expect(result.end.calls.map(\.name) == ["calculator", "current_date_time"])
        #expect(args(result.end.calls[0])?["expression"]?.string == "2+2")
        #expect(result.end.calls[1].argumentsJSON == "{}")
    }

    @Test func qwenCoderXMLCallsAreRead() {
        let text = "<tool_call>\n<function=web_search_exa>\n<parameter=query>\nswift news\n</parameter>\n<parameter=numResults>\n3\n</parameter>\n</function>\n</tool_call>"
        let call = run(.qwen, [text]).end.calls.first
        #expect(call?.name == "web_search_exa")
        #expect(call.flatMap(args)?["query"]?.string == "swift news")
        #expect(call.flatMap(args)?["numResults"]?.number == 3)
    }

    @Test func aCallThatCannotBeReadComesBackAsText() {
        let broken = "<tool_call>{not json}</tool_call>"
        let result = run(.qwen, [broken])
        #expect(result.end.calls.isEmpty)
        #expect(result.shown + result.end.text == broken, "nothing the model said is lost")
    }

    @Test func textAroundACallIsKept() {
        let result = run(.qwen, [#"A<tool_call>{"name":"x","arguments":{}}</tool_call>B"#])
        #expect(result.shown == "A")
        #expect(result.end.text == "B")
        #expect(result.end.calls.count == 1)
    }

    // MARK: Llama

    @Test func llamaPlainTextStreamsAtOnce() {
        var parser = LocalToolParser(format: .llama)
        #expect(parser.feed("The ") == "The ")
        #expect(parser.feed("answer") == "answer")
        #expect(parser.finish() == LocalToolParser.Finished(text: "", calls: []))
    }

    @Test func llamaReadsABareJSONCallWithParameters() {
        for chunks in [[#"{"name": "calculator", "parameters": {"expression": "6*7"}}"#], chars(#"  {"name": "calculator", "parameters": {"expression": "6*7"}}"#)] {
            let result = run(.llama, chunks)
            #expect(result.shown.isEmpty)
            #expect(result.end.calls.map(\.name) == ["calculator"])
            #expect(args(result.end.calls[0])?["expression"]?.string == "6*7")
        }
    }

    @Test func llamaReadsThePythonTagAndTheEndOfMessageToken() {
        let text = #"<|python_tag|>{"name": "current_date_time", "parameters": {}}<|eom_id|>"#
        for chunks in [[text], chars(text)] {
            let result = run(.llama, chunks)
            #expect(result.end.calls.map(\.name) == ["current_date_time"])
        }
    }

    @Test func llamaTextThatStartsWithABraceButIsNotACallIsNotLost() {
        let answer = #"{"colors": ["red", "blue"]}"#
        let result = run(.llama, [answer])
        #expect(result.end.calls.isEmpty)
        #expect(result.shown + result.end.text == answer)
    }

    @Test func llamaWaitsOnlyWhileTheStartIsUndecided() {
        var parser = LocalToolParser(format: .llama)
        #expect(parser.feed("  ") == "")
        #expect(parser.feed("<|pyth") == "")
        #expect(parser.feed("on rocks") == "  <|python rocks")
        #expect(parser.finish().calls.isEmpty)
    }

    // MARK: Gemma

    @Test func gemmaReadsKeywordCallsInAToolCodeBlock() {
        let text = "I will look it up.\n```tool_code\nweb_search_exa(query=\"swift \\\"7\\\"\", numResults=3, fresh=True, tags=['a', 'b'], skip=None)\n```"
        for chunks in [[text], chars(text)] {
            let result = run(.gemma, chunks)
            #expect(result.shown == "I will look it up.\n")
            let call = result.end.calls.first
            #expect(call?.name == "web_search_exa")
            let arguments = call.flatMap(args)
            #expect(arguments?["query"]?.string == "swift \"7\"")
            #expect(arguments?["numResults"]?.number == 3)
            #expect(arguments?["fresh"]?.bool == true)
            #expect(arguments?["tags"]?.array?.compactMap(\.string) == ["a", "b"])
            #expect(arguments?["skip"] == JSONValue.null)
        }
    }

    @Test func gemmaUnwrapsPrintAndModulePrefixes() {
        let text = "```tool_code\nprint(default_api.calculator(expression=\"1+(2*3)\"))\n```"
        let call = run(.gemma, [text]).end.calls.first
        #expect(call?.name == "calculator")
        #expect(call.flatMap(args)?["expression"]?.string == "1+(2*3)")
    }

    @Test func gemmaAcceptsAJSONCallAndNoArgumentsButNotPositionalOnes() {
        #expect(run(.gemma, ["```tool_code\n{\"name\": \"x\", \"arguments\": {\"a\": 1}}\n```"]).end.calls.map(\.name) == ["x"])
        #expect(run(.gemma, ["```tool_code\ncurrent_date_time()\n```"]).end.calls.first?.argumentsJSON == "{}")
        let positional = "```tool_code\ncalculator(\"1+1\")\n```"
        let result = run(.gemma, [positional])
        #expect(result.end.calls.isEmpty)
        #expect(result.shown + result.end.text == positional)
    }

    @Test func gemmaRejectsHalfWrittenCallsAndUnknownValues() {
        for line in ["calculator(expression=\"1+1\"", "calculator(expression=)", "calculator(expression=foo)", "calculator(a=[1, 2", "(a=1)", "calculator(a=\"x)"] {
            #expect(run(.gemma, ["```tool_code\n\(line)\n```"]).end.calls.isEmpty, "\(line)")
        }
    }

    @Test func gemmaReadsSeveralCallsOneToALine() {
        let text = "```tool_code\na()\n\nb(x=1)\n```"
        #expect(run(.gemma, [text]).end.calls.map(\.name) == ["a", "b"])
    }

    // MARK: No format

    @Test func withoutAFormatEverythingPassesThrough() {
        let text = "<tool_call>{}</tool_call>"
        let result = run(nil, [text])
        #expect(result.shown == text)
        #expect(result.end == LocalToolParser.Finished(text: "", calls: []))
    }
}

struct LocalToolFormatTests {
    private func local(_ id: String, name: String? = nil, source: ModelSource = .gguf) -> ModelDescriptor {
        ModelDescriptor(id: id, source: source, displayName: name ?? id, contextLength: nil, capabilities: [.chat], sizeBytes: nil, isInstalled: true)
    }

    private let search = ToolSpec(
        name: "web_search_exa", title: nil, description: "Search the web.",
        schema: #"{"type":"object","properties":{"query":{"type":"string"},"numResults":{"type":"integer"},"deep":{"type":"boolean"},"tags":{"type":"array"},"x":{"type":"number"},"o":{"type":"object"}},"required":["query"]}"#,
        isReadOnly: true)

    @Test func theFamilyDecidesTheFormat() {
        #expect(LocalToolFormat.detect(for: local("gguf/unsloth/Qwen3.5-4B-GGUF/q4.gguf")) == .qwen)
        #expect(LocalToolFormat.detect(for: local("mlx/mlx-community/gemma-4-e2b-it-4bit")) == .gemma)
        #expect(LocalToolFormat.detect(for: local("gguf/x/Llama-3.2-3B-Instruct-GGUF/q4.gguf")) == .llama)
        #expect(LocalToolFormat.detect(for: local("mlx/mlx-community/Meta-Llama3.1-8B")) == .llama)
        #expect(LocalToolFormat.detect(for: local("gguf/x/Llama-2-7B/q4.gguf")) == nil, "Llama 2 has no tool format")
        #expect(LocalToolFormat.detect(for: local("gguf/x/SmolLM3/q4.gguf")) == nil)
        #expect(LocalToolFormat.detect(for: local("anyrouter/qwen/qwen3", source: .anyrouter)) == nil, "only on-device models")
        #expect(LocalToolFormat.detect(for: local("apple/foundation", source: .apple)) == nil)
    }

    @Test func eachFormatNamesTheToolsAndTheWayToCallOne() {
        let qwen = LocalToolFormat.qwen.instructions(for: [search])
        #expect(qwen.contains("<tools>") && qwen.contains("<tool_call>") && qwen.contains("web_search_exa"))
        #expect(qwen.contains(#""type":"function""#))
        let llama = LocalToolFormat.llama.instructions(for: [search])
        #expect(llama.contains(#"{"name": "<tool name>", "parameters""#) && llama.contains("web_search_exa"))
        let gemma = LocalToolFormat.gemma.instructions(for: [search])
        #expect(gemma.contains("tool_code") && gemma.contains("tool_output"))
    }

    @Test func gemmaGetsPythonSignaturesWithRequiredArgumentsFirst() {
        let text = LocalToolFormat.gemma.instructions(for: [search])
        #expect(text.contains(#"def web_search_exa(query: str, deep: bool = None, numResults: int = None, o: dict = None, tags: list = None, x: float = None) -> str:"#))
        #expect(text.contains("\"\"\"Search the web.\"\"\""))
        let bare = ToolSpec(name: "t", title: nil, description: "d", schema: "not json", isReadOnly: true)
        #expect(LocalToolFormat.gemma.instructions(for: [bare]).contains("def t() -> str:"))
        #expect(LocalToolFormat.qwen.instructions(for: [bare]).contains(#""parameters":{"properties":{},"type":"object"}"#), "no arguments, as the cloud gets it")
    }

    @Test func resultsGoBackInTheFormOfTheFamily() {
        let results = [(name: "a", text: "one"), (name: "b", text: "two")]
        #expect(LocalToolFormat.qwen.resultMessage(results) == "<tool_response>\none\n</tool_response>\n<tool_response>\ntwo\n</tool_response>")
        #expect(LocalToolFormat.llama.resultMessage(results) == "The tool a returned:\none\n\nThe tool b returned:\ntwo")
        #expect(LocalToolFormat.gemma.resultMessage(results) == "```tool_output\none\n```\n```tool_output\ntwo\n```")
    }
}

/// A base engine that plays one reply per call and keeps what it was asked.
private final class Rounds: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String]
    private(set) var messages: [[ModelMessage]] = []
    private(set) var systemPrompts: [String?] = []
    private(set) var params: [GenerationParams] = []
    private(set) var sessionIDs: [UUID?] = []

    init(_ replies: [String]) { self.replies = replies }

    func next(_ request: ModelRequest) -> String {
        lock.withLock {
            messages.append(request.prompt.messages)
            systemPrompts.append(request.prompt.system)
            params.append(request.settings)
            sessionIDs.append(request.sessionID)
            return replies.isEmpty ? "done" : replies.removeFirst()
        }
    }
}

private struct RoundsEngine: ModelProvider {
    let source: ModelSource = .gguf
    let rounds: Rounds
    let models: [ModelDescriptor]
    /// Pieces per reply, to prove calls survive streaming.
    var pieces = 3

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let text = rounds.next(request)
            let size = max(1, text.count / pieces)
            return AsyncThrowingStream { continuation in
                var rest = Substring(text)
                while !rest.isEmpty {
                    continuation.yield(.text(String(rest.prefix(size))))
                    rest = rest.dropFirst(size)
                }
                continuation.yield(.usage(Usage(input: 10, output: 5)))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
        }
    }
}

private struct AnswerHost: ToolHost {
    var specs: [ToolSpec] = [ToolSpec(name: "web_search_exa", title: nil, description: "Search.", schema: #"{"type":"object"}"#, isReadOnly: true)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "found: \(call.argumentsJSON)", isError: call.name == "boom")
    }
}

/// Answers every call with a 6,000-character page, the most a device model's tool profile lets through.
private struct LongPageHost: ToolHost {
    var specs: [ToolSpec] = [ToolSpec(name: "web_search_exa", title: nil, description: "Search.", schema: #"{"type":"object"}"#, isReadOnly: true)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: String(repeating: "Long page text. ", count: 375), isError: false)
    }
}

struct LocalToolTextTests {
    private let qwen = ModelDescriptor(
        id: "gguf/unsloth/Qwen3.5-4B-GGUF/q4.gguf", source: .gguf, displayName: "Qwen 3.5 4B", contextLength: nil,
        capabilities: [.chat], sizeBytes: nil, isInstalled: true)
    private let other = ModelDescriptor(
        id: "gguf/x/Phi-4/q4.gguf", source: .gguf, displayName: "Phi 4", contextLength: nil,
        capabilities: [.chat], sizeBytes: nil, isInstalled: true)
    private let call = #"<tool_call>{"name": "web_search_exa", "arguments": {"query": "swift"}}</tool_call>"#

    /// The same search for page `n`: calls with other arguments, so none is a repeat (agent v2 U21).
    private func pageCall(_ n: Int) -> String {
        #"<tool_call>{"name": "web_search_exa", "arguments": {"query": "swift", "page": #(n)}}</tool_call>"#
    }

    private func engine(_ replies: [String], enabled: Bool = true) -> (TextToolsEngine, Rounds) {
        let rounds = Rounds(replies)
        let base = RoundsEngine(rounds: rounds, models: [qwen, other])
        let ids = Counter()
        return (TextToolsEngine(wrapping: base, isEnabled: { enabled }, makeID: { "id\(ids.next())" }), rounds)
    }

    private func collect(_ stream: AsyncThrowingStream<ModelPart, Error>) async throws -> [ModelPart] {
        var all: [ModelPart] = []
        for try await delta in stream { all.append(delta) }
        return all
    }

    private func text(_ deltas: [ModelPart]) -> String {
        deltas.compactMap { if case .text(let piece) = $0 { piece } else { nil } }.joined()
    }

    @Test func onlyFamiliesWithAFormatGetTheToolsCapabilityAndOnlyWhenSwitchedOn() async throws {
        let on = try await engine([]).0.availableModels()
        #expect(on.map { $0.capabilities.contains(.tools) } == [true, false])
        let off = try await engine([], enabled: false).0.availableModels()
        #expect(off.allSatisfy { !$0.capabilities.contains(.tools) })
        #expect(engine([]).0.source == .gguf)
    }

    /// Agent design E4: four rounds of long results at 8,192 tokens. Every request fits the window less the answer's room.
    @Test func fourRoundsOfLongPagesEachFitTheWindow() async throws {
        let model = ModelDescriptor(
            id: qwen.id, source: .gguf, displayName: "Qwen", contextLength: 8192, capabilities: [.chat], sizeBytes: nil, isInstalled: true)
        let rounds = Rounds([pageCall(1), pageCall(2), pageCall(3), "Done."])
        let engine = TextToolsEngine(wrapping: RoundsEngine(rounds: rounds, models: [model]), isEnabled: { true })
        let question = [ModelMessage(role: .user, content: "news?")]
        _ = try await collect(Agent(model: engine.model(for: model), prompt: ModelPrompt(system: "Be brief.", messages: question), host: LongPageHost()).run())
        #expect(rounds.messages.count == 4)
        let window = try #require(CompactionLogic.window(for: model))
        for (sent, system) in zip(rounds.messages, rounds.systemPrompts) {
            let used = sent.reduce(TokenCountLogic.estimate(system ?? "")) { $0 + TokenCountLogic.estimate($1.content) + PromptAssembler.perMessageTokens }
            #expect(used <= ContextBudget(window: window, onDevice: true).limit)
        }
        #expect(rounds.messages.last?.last?.content.contains("[Cut to fit the model's window.]") == true)
    }

    /// Agent v2 U2: a photo question that calls a tool. Round 2 adds a user message with the results and no photo; the
    /// photo must still reach the model as an image with its marker, not as the text read from it.
    @Test func thePhotoStaysAnImageInEveryRoundOfAToolRun() async throws {
        let (engine, rounds) = engine([call, "A red bike."])
        let photo = ChatAttachment(
            id: UUID(), kind: .image, filename: "bike.jpg", utType: "public.jpeg", byteCount: 1, relativePath: "t/bike.jpg")
        let question = ModelMessage(role: .user, content: "what is this?", attachments: [photo])
        _ = try await collect(Agent(model: engine.model(for: qwen), prompt: ModelPrompt(messages: [question]), host: AnswerHost()).run())
        #expect(rounds.messages.count == 2)
        for (index, sent) in rounds.messages.enumerated() {
            let params = rounds.params[index]
            #expect(params.imagesFrom == question.id)
            #expect(GGUFEngine.hasImages(sent, from: params.imagesFrom))
            let built = VisionInput.prompt(from: sent, systemPrompt: rounds.systemPrompts[index], imagesFrom: params.imagesFrom)
            #expect(built.images.map(\.filename) == ["bike.jpg"])
            #expect(built.messages.contains { $0.content.hasPrefix(VisionInput.defaultMarker) })
        }
        #expect(!GGUFEngine.hasImages(rounds.messages[1]), "by the last user message alone, round 2 would have lost the photo")
    }

    @Test func aCallIsRunThroughTheHostAndTheAnswerComesAfterIt() async throws {
        let (engine, rounds) = engine(["Looking. " + call, "It is Swift 7."])
        let deltas = try await collect(Agent(model: engine.model(for: qwen), prompt: ModelPrompt(system: "Be brief.", messages: [ModelMessage(role: .user, content: "news?")]), host: AnswerHost()).run())
        #expect(text(deltas) == "Looking. It is Swift 7.")
        let calls = deltas.compactMap { if case .toolCall(let call) = $0 { call } else { nil } }
        let results = deltas.compactMap { if case .toolResult(let result) = $0 { result } else { nil } }
        #expect(calls.map(\.id) == ["id1"])
        #expect(calls.first?.name == "web_search_exa")
        #expect(results.first?.text == #"found: {"query":"swift"}"#)
        #expect(deltas.last == .finish(reason: "stop"))
        #expect(deltas.contains(.usage(Usage(input: 20, output: 10))), "usage adds up over the rounds")

        let prompts = rounds.systemPrompts
        #expect(prompts[0]?.hasPrefix("Be brief.") == true)
        #expect(prompts[0]?.contains("<tools>") == true)
        let second = rounds.messages[1]
        #expect(second.map(\.role) == [.user, .assistant, .user])
        #expect(second[1].content == "Looking. " + call, "the model sees its own call")
        #expect(second[2].content.hasPrefix("<tool_response>"))
        #expect(second[2].content.contains("found:"))
    }

    /// Agent v2 U14: the chat's id, set by the chat's middleware in front of the local model, reaches the model on every
    /// round, with tools and without, since the model keeps its context by it.
    @Test func everyRoundCarriesTheChatsSessionID() async throws {
        let chat = UUID()
        let (withTools, toolRounds) = engine(["Looking. " + call, "It is Swift 7."])
        _ = try await collect(Agent(model: withTools.model(for: qwen).using(CloudCacheMiddleware(sessionID: chat)), prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "news?")]), host: AnswerHost()).run())
        #expect(toolRounds.sessionIDs == [chat, chat])
        let (plain, plainRounds) = engine(["Hi."])
        _ = try await collect(Agent(model: plain.model(for: qwen).using(CloudCacheMiddleware(sessionID: chat)), prompt: ModelPrompt(messages: [ModelMessage(role: .user, content: "hi")]), host: nil).run())
        _ = try await collect(plain.model(for: qwen).stream(ModelRequest(prompt: ModelPrompt(messages: []))))
        #expect(plainRounds.sessionIDs == [chat, nil], "a request outside a chat has none")
    }

    @Test func aReplyWithoutACallEndsAfterOneRound() async throws {
        let (engine, rounds) = engine(["Just words."])
        let deltas = try await collect(Agent(model: engine.model(for: qwen), prompt: ModelPrompt(messages: []), host: AnswerHost()).run())
        #expect(text(deltas) == "Just words.")
        #expect(rounds.messages.count == 1)
    }

    @Test func aModelThatKeepsCallingIsAskedToAnswerOnTheLastRound() async throws {
        let (engine, rounds) = engine((1...10).map { pageCall($0) })
        let deltas = try await collect(Agent(model: engine.model(for: qwen), prompt: ModelPrompt(messages: []), host: AnswerHost()).run())
        #expect(rounds.messages.count == LocalToolText.maxRounds)
        // Agent v2 U9: the tool text stays on the last round too, so the prompt's start is the same in every round.
        #expect(Set(rounds.systemPrompts).count == 1, "one system prompt for the whole run")
        #expect(rounds.systemPrompts.last.flatMap { $0 }?.contains("<tools>") == true)
        #expect(rounds.messages.last?.last?.content.hasSuffix(LocalToolText.answerNow) == true, "the last round is told to answer")
        #expect(rounds.messages.dropLast().allSatisfy { $0.last?.content.hasSuffix(LocalToolText.answerNow) != true })
        #expect(deltas.compactMap { if case .toolCall(let call) = $0 { call } else { nil } }.count == LocalToolText.maxRounds - 1)
        #expect(text(deltas).contains("<tool_call>"), "a call on the last round is shown, not run")
    }

    @Test func aFailedToolIsReportedAndTheModelStillAnswers() async throws {
        let boom = #"<tool_call>{"name": "boom", "arguments": {}}</tool_call>"#
        let (engine, rounds) = engine([boom, "Sorry, that failed."])
        let deltas = try await collect(Agent(model: engine.model(for: qwen), prompt: ModelPrompt(messages: []), host: AnswerHost()).run())
        #expect(rounds.messages[1].last?.content.contains("Error: found:") == true)
        #expect(text(deltas) == "Sorry, that failed.")
    }

    @Test func withoutToolsASwitchOrAFormatTheBaseEngineIsUsedUntouched() async throws {
        let cases: [((TextToolsEngine, Rounds), ModelDescriptor, (any ToolHost)?)] = [
            (engine([call]), qwen, nil),
            (engine([call]), qwen, AnswerHost(specs: [])),
            (engine([call], enabled: false), qwen, AnswerHost()),
            (engine([call]), other, AnswerHost()),
        ]
        for (pair, model, host) in cases {
            let deltas = try await collect(Agent(model: pair.0.model(for: model), prompt: ModelPrompt(system: "x", messages: []), host: host).run())
            #expect(text(deltas) == call)
            #expect(pair.1.systemPrompts == ["x"])
        }
        let (plain, rounds) = engine(["hi"])
        _ = try await collect(plain.model(for: qwen).stream(ModelRequest(prompt: ModelPrompt(messages: []))))
        #expect(rounds.messages.count == 1)
    }
}

/// Agent v2 U5b: a local model reads the turn after a tool run as that run's last prompt, then the answer, so its KV
/// cache stays valid.
struct LocalReplayTests {
    private let round = AgentRound(
        text: "<tool_call>\n{\"name\": \"calculator\", \"arguments\": {}}\n</tool_call>",
        calls: [ToolCall(id: "c1", name: "calculator", argumentsJSON: "{}")],
        results: [ToolResult(callID: "c1", name: "calculator", text: "4", isError: false)])

    @Test func aReplySentWithItsRunIsRenderedAsTheRunSentIt() {
        let question = ModelMessage(role: .user, content: "What is 2 + 2?")
        let reply = ModelMessage(id: UUID(), replaying: [round, AgentRound(text: "It is 4.", calls: [], results: [])], createdAt: Date())
        let rendered = LocalToolText.rendered([question, reply], format: .qwen)
        let run = LocalToolText.rendered(round, format: .qwen)
        #expect(rendered.map(\.role) == [.user, .assistant, .user, .assistant])
        #expect(rendered.map(\.content) == [question.content] + run.map(\.content) + ["It is 4."])
        #expect(rendered.last?.id == reply.id)
        let silent = ModelMessage(id: UUID(), replaying: [round, AgentRound(text: "", calls: [], results: [])], createdAt: Date())
        #expect(LocalToolText.rendered([silent], format: .qwen).count == 2, "no answer text, no answer message")
    }

    @Test func aModelWithoutAToolFormatGetsTheMessagesAsTheyAre() {
        let reply = ModelMessage(id: UUID(), replaying: [round, AgentRound(text: "It is 4.", calls: [], results: [])], createdAt: Date())
        let phi = ModelDescriptor(id: "gguf/x/phi/q4.gguf", source: .gguf, displayName: "Phi", capabilities: [.chat], isInstalled: true)
        #expect(LocalToolText.rendered([reply], for: phi) == [reply])
        let qwen = ModelDescriptor(id: "gguf/x/Qwen3.5-4B-GGUF/q4.gguf", source: .gguf, displayName: "Qwen", capabilities: [.chat], isInstalled: true)
        #expect(LocalToolText.rendered([reply], for: qwen).count == 3)
    }
}

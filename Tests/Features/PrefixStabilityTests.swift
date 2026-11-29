import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// Prefix stability (agent v2 U5, agent design E2). Scripted chats record every request the model gets, and
/// `PrefixProbe` holds each request to the one before it. Every cache depends on a byte-stable prefix: the local KV cache
/// (U11), Apple's session (U15) and the provider caches behind AnyRouter (U16) each reuse a request only as far as it
/// repeats the one before it. A break is paid again on every turn, in seconds on a phone and in full-price input tokens
/// in the cloud.
///
/// The breakers this probe found are fixed by U6 to U9, so no scenario is a known issue now. A new breaker goes in a
/// `withKnownIssue` entry that names the unit that removes it.
///
/// Two U10 breakers are out of the probe's sight. JSON key order: the probe writes each object again with sorted keys,
/// since Swift orders a dictionary's keys by a seed taken from its storage address. The tool digest's localized words: the
/// app ships no translations and a test process cannot change its language, so the digest changes only across a relaunch
/// in another language. U10's golden tests cover both.
@MainActor
struct PrefixStabilityTests {
    // MARK: The probe

    private func data(_ text: String) -> Data { Data(text.utf8) }

    private func request(
        tools: String = "", system: String = "", messages: String, planned: PrefixProbe.PlannedBreak? = nil
    ) -> PrefixProbe.Request {
        PrefixProbe.Request(tools: data(tools), system: data(system), messages: data(messages), planned: planned)
    }

    @Test func aRequestThatStartsWithThePreviousOneKeepsIt() {
        #expect(PrefixProbe.firstDivergence(previous: data("abc"), next: data("abcdef")) == nil)
        #expect(PrefixProbe.firstDivergence(previous: data("abc"), next: data("abc")) == nil)
        #expect(PrefixProbe.firstDivergence(previous: Data(), next: data("a")) == nil)
    }

    @Test func theFirstChangedByteIsWhereACacheStopsReading() {
        #expect(PrefixProbe.firstDivergence(previous: data("abcdef"), next: data("abXdef")) == 2)
        #expect(PrefixProbe.firstDivergence(previous: data("abcdef"), next: data("abc")) == 3, "a shorter request lost the end")
    }

    /// Tools and the system message come first, so any change there, a tool added at the end included, moves every byte
    /// after it. Messages may only grow.
    @Test func toolsAndTheSystemMessageStayAndMessagesOnlyGrow() {
        let breaks = PrefixProbe.breaks([
            request(tools: "t", system: "s", messages: "a"),
            request(tools: "t", system: "s", messages: "ab"),
            request(tools: "tt", system: "s", messages: "ab"),
            request(tools: "tt", system: "S", messages: "ab"),
            request(tools: "tt", system: "S", messages: "aXc"),
        ])
        #expect(breaks == [
            PrefixProbe.Break(request: 2, part: .tools, offset: 1),
            PrefixProbe.Break(request: 3, part: .system, offset: 0),
            PrefixProbe.Break(request: 4, part: .messages, offset: 1),
        ])
        #expect(breaks.first?.description == "request 2 changed its tools at byte 1")
    }

    /// Clearing old results, compaction and dropping old photos start over on purpose, and the run's record says so.
    @Test func aBreakTheRunPlannedIsAllowedAndOnlyThatRequest() {
        for planned in PrefixProbe.PlannedBreak.allCases {
            let breaks = PrefixProbe.breaks([
                request(system: "s", messages: "old turns"),
                request(system: "s", messages: "summary", planned: planned),
                request(system: "s", messages: "summary and more"),
                request(system: "s", messages: "summary, cut"),
            ])
            #expect(breaks == [PrefixProbe.Break(request: 3, part: .messages, offset: 7)], "\(planned)")
        }
    }

    @Test func aCloudBodyReadsAsToolsThenSystemThenMessagesWithSortedKeys() throws {
        let body = #"{"temperature":0.7,"messages":[{"role":"system","content":"Be brief."},{"role":"user","content":"hi"}],"#
            + #""tools":[{"type":"function","function":{"name":"calc"}}],"stream":true}"#
        let request = try PrefixProbe.Request(cloudBody: data(body))
        #expect(String(decoding: request.tools, as: UTF8.self) == #"{"function":{"name":"calc"},"type":"function"}"# + "\n")
        #expect(String(decoding: request.system, as: UTF8.self) == #"{"content":"Be brief.","role":"system"}"# + "\n")
        #expect(String(decoding: request.messages, as: UTF8.self) == #"{"content":"hi","role":"user"}"# + "\n")
        let bare = try PrefixProbe.Request(cloudBody: data(#"{"messages":[]}"#))
        #expect(bare.tools.isEmpty && bare.system.isEmpty && bare.messages.isEmpty)
        #expect(throws: TestFailure.self) { _ = try PrefixProbe.Request(cloudBody: data("[]")) }
    }

    @Test func aLocalPromptReadsAsTheSystemPromptThenEachMessage() throws {
        let request = try PrefixProbe.Request(localSystem: nil, messages: [ModelMessage(role: .user, content: "hi")])
        #expect(request.tools.isEmpty && request.system.isEmpty)
        #expect(String(decoding: request.messages, as: UTF8.self) == #"{"content":"hi","role":"user"}"# + "\n")
        let prompted = try PrefixProbe.Request(localSystem: "Tools", messages: [])
        #expect(String(decoding: prompted.system, as: UTF8.self) == "Tools")
    }

    // MARK: Cloud chats

    /// The plain case every cache is built for: each turn only adds to the request before it.
    @Test func threePlainTurnsKeepThePrefix() async throws {
        let rig = try await CloudPrefixRig.make()
        for text in ["Hello", "Tell me more", "Thanks"] { await rig.send(text) }
        let requests = try rig.requests()
        #expect(requests.count == 3)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// A recalled memory is stored with its question and sent with it again on every later turn (U6).
    @Test func aRecallHitStaysWithItsQuestion() async throws {
        let rig = try await CloudPrefixRig.make()
        try rig.store.add("My dog is called Mochi", kind: .fact)
        await rig.send("What treats can Mochi eat?")
        await rig.send("Thanks")
        let requests = try rig.requests()
        #expect(requests.count == 2)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// Forget takes the item out of the question that recalled it too (agent design E10). That chat's next request starts
    /// over at that question.
    @Test func aForgottenMemoryLeavesEveryLaterRequest() async throws {
        let rig = try await CloudPrefixRig.make()
        try rig.store.add("My dog is called Mochi", kind: .fact)
        await rig.send("What treats can Mochi eat?")
        let hit = try #require(rig.vm.messages.last?.memoryHits.first)
        try rig.store.forget(hit.memoryID)
        await rig.send("Thanks")
        let bodies = rig.bodies.entries.map { String(decoding: $0, as: UTF8.self) }
        #expect(bodies.count == 2)
        #expect(bodies.first?.contains("My dog is called Mochi") == true)
        #expect(bodies.last?.contains("My dog is called Mochi") == false)
    }

    /// "Don't use memory in this chat" applies from the next request to what earlier questions recalled too (agent
    /// design E8): no later request carries the recalled text, while the request already sent stays as it was. A
    /// privacy regression of U6 (fixed in f0b8fe5) replayed the stored recall after memory was turned off.
    @Test func memoryTurnedOffForTheChatLeavesEarlierRecallsOut() async throws {
        let rig = try await CloudPrefixRig.make()
        try rig.store.add("My dog is called Mochi", kind: .fact)
        await rig.send("What treats can Mochi eat?")
        let sentBefore = rig.bodies.entries
        rig.vm.setMemoryOff(true)
        await rig.send("Thanks")
        await rig.send("And one more question")
        let bodies = rig.bodies.entries.map { String(decoding: $0, as: UTF8.self) }
        #expect(bodies.count == 3)
        #expect(Array(rig.bodies.entries.prefix(sentBefore.count)) == sentBefore, "what was sent before stays as it was")
        #expect(bodies.first?.contains("My dog is called Mochi") == true)
        #expect(bodies.dropFirst().allSatisfy { !$0.contains("My dog is called Mochi") }, "no later request carries the recall")
    }

    /// The attachment tools are listed from the first message, since the tools come before everything else a provider
    /// caches (U7).
    @Test func aPhotoInTheSecondTurnKeepsTheToolList() async throws {
        let rig = try await CloudPrefixRig.make()
        defer { rig.temp.cleanup() }
        await rig.send("Hello")
        rig.vm.attachImages([(data: pngData(width: 64, height: 64), filename: "photo.png")])
        await rig.vm.finishIngesting()
        await rig.send("What is in this photo?")
        await rig.send("Thanks")
        let requests = try rig.requests()
        #expect(requests.count == 3)
        #expect(PrefixProbe.breaks(requests).isEmpty, "the photo itself is sent with the same bytes every turn")
    }

    /// An @mention keeps the chat's tools and skills index; the hint is stored with its question (U6, U7).
    @Test func anAtMentionKeepsThePrefix() async throws {
        let rig = try await CloudPrefixRig.make()
        let exa = MentionItem(kind: .plugin(sourceID: "exa"), title: "Exa", trailing: "Plugin", icon: .asset("Logo-exa"))
        await rig.send("Hello")
        await rig.send("What is new in Swift?", mentioning: exa)
        await rig.send("Thanks")
        let requests = try rig.requests()
        #expect(requests.count == 3)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// The profile sits in the system message, the start of every request. The chat keeps the text it started with, so
    /// an edit applies from the next chat (U8).
    @Test func editingAProfileItemKeepsTheSystemMessage() async throws {
        let rig = try await CloudPrefixRig.make()
        let item = try rig.store.add("Answer in short sentences.", kind: .preference)
        await rig.send("Hello")
        try rig.store.edit(item, text: "Answer in long sentences.")
        await rig.send("Tell me more")
        let requests = try rig.requests()
        #expect(requests.count == 2)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// Vietnamese text in the profile, the questions and a tool run keeps its bytes from turn to turn. The rounds of a
    /// tool run extend each other, and the turn after it sends the run's rounds again as they were sent (U5b).
    @Test func aVietnameseChatWithAToolReplyKeepsItsBytes() async throws {
        let rig = try await CloudPrefixRig.make()
        try rig.store.add("Trả lời bằng tiếng Việt.", kind: .preference)
        rig.script.then(.call(name: "calculator", arguments: #"{"expression":"2 + 2"}"#), .text("Bằng 4."))
        await rig.send("Tính giúp tôi 2 + 2")
        await rig.send("Cảm ơn bạn")
        await rig.send("Còn 3 + 3 thì sao?")
        let requests = try rig.requests()
        #expect(requests.count == 4)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// Every request of a cloud chat, a tool round's included, carries the chat's id as `session_id`, so the router sends
    /// the next one to the upstream whose cache is warm (U16). Cache breakpoints stay off until the live check passes,
    /// even for an Anthropic model.
    @Test func everyRequestOfAChatCarriesItsIDAsTheSession() async throws {
        let rig = try await CloudPrefixRig.make(modelID: "anthropic/claude-sonnet-4-6")
        rig.script.then(.call(name: "calculator", arguments: #"{"expression":"2 + 2"}"#), .text("4."))
        await rig.send("What is 2 + 2?")
        await rig.send("Thanks")
        let threadID = try #require(rig.vm.thread?.id.uuidString)
        let bodies = rig.bodies.entries
        let sessions = bodies.map { (try? JSONSerialization.jsonObject(with: $0) as? [String: Any])?["session_id"] as? String }
        #expect(sessions == [threadID, threadID, threadID])
        #expect(!bodies.contains { String(decoding: $0, as: UTF8.self).contains("cache_control") })
        #expect(PrefixProbe.breaks(try rig.requests()).isEmpty)
    }

    // MARK: Local chats

    /// A local model reads its tools in the system prompt. Offline, the web tools stay listed and answer that they are not
    /// available, so the start of the prompt, and the KV cache with it, stays (U7).
    @Test func goingOfflineKeepsALocalModelsToolText() async throws {
        let rig = try await LocalPrefixRig.make(model: LocalPrefixRig.withTools)
        await rig.send("Hello there")
        rig.connection.isOnline = false
        await rig.send("Tell me more")
        rig.connection.isOnline = true
        await rig.send("Thanks")
        let requests = try rig.requests()
        #expect(requests.count == 3)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// Four rounds: a call that fails, the same call twice more (its earlier error, then the stop, agent v2 U21), and the
    /// round that must answer without tools. Each round re-reads the whole prompt when the start of it changes. U9 keeps
    /// the tool text in the last round's system prompt and asks for the answer at the end of its newest message, so this
    /// one holds.
    @Test func theForcedLastRoundOfALocalToolRunKeepsThePrefix() async throws {
        let rig = try await LocalPrefixRig.make(model: LocalPrefixRig.withTools)
        let call = ScriptedReply.call(name: "calculator", arguments: #"{"expression": "1 / 0"}"#)
        rig.script.then(call, call, call, .text("It cannot be divided by zero."))
        await rig.send("What is 1 / 0?")
        let requests = try rig.requests()
        #expect(requests.count == 4)
        let last = try #require(rig.prompts.entries.last)
        #expect(last.messages.last?.content.hasSuffix(LocalToolText.answerNow) == true, "the fourth round is the forced one")
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// The turn after a local tool run starts with that run's last prompt: the call as the model wrote it, the results
    /// message and the answer (U5b), so a kept KV cache stays valid.
    @Test func theTurnAfterALocalToolRunKeepsThePrefix() async throws {
        let rig = try await LocalPrefixRig.make(model: LocalPrefixRig.withTools)
        rig.script.then(.call(name: "calculator", arguments: #"{"expression": "2 + 2"}"#), .text("<think>Add them.</think>It is 4."))
        await rig.send("What is 2 + 2?")
        await rig.send("Thanks")
        let requests = try rig.requests()
        #expect(requests.count == 3)
        let last = try #require(rig.prompts.entries.last)
        #expect(last.messages.map(\.role) == [.user, .assistant, .user, .assistant, .user], "the run's rounds, then its answer")
        #expect(last.messages.dropLast().last?.content == "It is 4.", "the answer goes back without its reasoning")
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }

    /// Web results for a model without tools are stored with their question and sent with it again (U6).
    @Test func webResultsAreSentOnlyWithTheirOwnQuestion() async throws {
        let answer = ToolResult(
            callID: "search", name: "web_search_exa",
            text: "Title: Swift 7 ships\nURL: https://example.com/swift-7\nHighlights:\nSwift 7 is out with faster builds.", isError: false)
        let rig = try await LocalPrefixRig.make(
            model: LocalPrefixRig.withoutTools, search: PreSearcher(isOn: { _ in true }, search: { _, _ in answer }))
        await rig.send("What is the latest Swift news?")
        await rig.send("Thanks, that helps")
        let requests = try rig.requests()
        #expect(requests.count == 2)
        #expect(PrefixProbe.breaks(requests).isEmpty)
    }
}

// MARK: Scripted chats

/// What the scripted model answers, one reply per request. Once the script runs out it answers "reply N".
private enum ScriptedReply: Sendable {
    case text(String)
    case call(name: String, arguments: String)

    /// The reply as an AnyRouter stream.
    func stream(number: Int) -> StubRegistry.Reply {
        let delta: [String: Any]
        let finish: String
        switch self {
        case .text(let text):
            delta = ["content": text]
            finish = "stop"
        case .call(let name, let arguments):
            let call: [String: Any] = [
                "index": 0, "id": "call_\(number)", "type": "function", "function": ["name": name, "arguments": arguments],
            ]
            delta = ["tool_calls": [call]]
            finish = "tool_calls"
        }
        let chunk = (try? JSONSerialization.data(withJSONObject: ["choices": [["delta": delta]]])) ?? Data()
        let events = [String(decoding: chunk, as: UTF8.self), #"{"choices":[{"delta":{},"finish_reason":"\#(finish)"}]}"#, "[DONE]"]
        return StubRegistry.Reply(body: Data(events.map { "data: \($0)\n\n" }.joined().utf8))
    }

    /// The reply as a Qwen-family local model writes it.
    var qwenText: String {
        switch self {
        case .text(let text): text
        case .call(let name, let arguments): "<tool_call>\n{\"name\": \"\(name)\", \"arguments\": \(arguments)}\n</tool_call>"
        }
    }
}

private final class ReplyScript: @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [ScriptedReply] = []

    func then(_ replies: ScriptedReply...) { lock.withLock { queue += replies } }

    func reply(to number: Int) -> ScriptedReply {
        lock.withLock { queue.isEmpty ? .text("reply \(number)") : queue.removeFirst() }
    }
}

/// Every request one test's model got, in order. Written off the main actor by the stub and the engine.
private final class RequestLog<Entry: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [Entry] = []

    var entries: [Entry] { lock.withLock { raw } }

    /// The entry's number, from 1.
    func record(_ entry: Entry) -> Int { lock.withLock { raw.append(entry); return raw.count } }
}

private struct AllowsEveryCall: ToolApproving {
    func decide(_ request: ToolApprovalRequest) async -> ToolDecision { .allowOnce }
}

/// The app's own tool registry, so each request gets the tool list the app would build for it.
@MainActor
private func appToolRegistry() -> ToolRegistry {
    let defaults = testDefaults()
    let integrations = IntegrationsStore(
        defaults: defaults, credentials: FakeCredentialStore(), anyRouterToken: { nil }, session: MCPStubProtocol.session())
    return ToolRegistry(integrations: integrations, publicSources: ToolSourceCatalog.publicSources, defaults: defaults)
}

/// URLProtocol hands the body over as a stream.
private func bodyData(of request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

/// A chat with a tool-calling vision model on AnyRouter, behind a stubbed endpoint that records every request body.
@MainActor
private struct CloudPrefixRig {
    let vm: ChatViewModel
    let context: ModelContext
    let bodies: RequestLog<Data>
    let script: ReplyScript
    let temp: TempAttachments
    var store: MemoryStore { MemoryStore(context: context) }

    static func make(modelID: String = "test/model") async throws -> CloudPrefixRig {
        let catalog = #"{"data":[{"id":"\#(modelID)","name":"Test","category":"text","capabilities":["chat","function-calling"],"#
            + #""architecture":{"input_modalities":["text","image"],"output_modalities":["text"]}}]}"#
        let bodies = RequestLog<Data>()
        let script = ReplyScript()
        let api = StubbedAPI { request in
            guard request.url?.path.hasSuffix("/chat/completions") == true else { return StubRegistry.Reply(body: Data(catalog.utf8)) }
            let number = bodies.record(bodyData(of: request))
            return script.reply(to: number).stream(number: number)
        }
        let temp = TempAttachments()
        let registry = ModelRegistry()
        registry.register(AnyRouterEngine(tokens: FakeTokens("k"), config: api.config, session: api.session, attachments: temp.store))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let tools = appToolRegistry()
        let vm = ChatViewModel(
            thread: nil, context: context, registry: registry, settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { tools.makeHost(approver: $0.approver ?? AllowsEveryCall(), context: $0) },
            isOnline: { true }, attachments: temp.store)
        vm.choose(try #require(models.models.first { $0.id == "anyrouter/" + modelID }))
        return CloudPrefixRig(vm: vm, context: context, bodies: bodies, script: script, temp: temp)
    }

    func send(_ text: String, mentioning item: MentionItem? = nil) async {
        vm.input = text
        if let item { vm.addMention(item) }
        await vm.send()?.value
    }

    func requests() throws -> [PrefixProbe.Request] {
        try bodies.entries.map(PrefixProbe.Request.init(cloudBody:))
    }
}

/// What a local engine was asked: the system prompt and the messages, before the chat template.
private struct LocalPrompt: Sendable {
    let system: String?
    let messages: [ModelMessage]
}

/// A GGUF engine that writes what the script says and records every prompt it gets. `TextToolsEngine` gives it the tool
/// text the llama.cpp model writes itself, so the tool rounds and the forced last round are the app's own.
private struct PromptRecordingEngine: ModelProvider {
    let models: [ModelDescriptor]
    let prompts: RequestLog<LocalPrompt>
    let script: ReplyScript

    var source: ModelSource { .gguf }

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let number = prompts.record(LocalPrompt(system: request.prompt.system, messages: request.prompt.messages))
            let text = script.reply(to: number).qwenText
            return AsyncThrowingStream { continuation in
                continuation.yield(.text(text))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
        }
    }
}

@MainActor
private final class OnlineSwitch {
    var isOnline = true
}

/// A chat with a local model on the app's tool loop and tool registry.
@MainActor
private struct LocalPrefixRig {
    /// "qwen" in the name gives it the Qwen tool format, so it gets tools.
    static let withTools = testModel(id: "gguf/qwen-3-probe", source: .gguf)
    /// No tool format: questions about now get a web search in front of them instead.
    static let withoutTools = testModel(id: "gguf/phi-probe", source: .gguf)

    let vm: ChatViewModel
    let prompts: RequestLog<LocalPrompt>
    let script: ReplyScript
    let connection: OnlineSwitch

    static func make(model: ModelDescriptor, search: PreSearcher = .none) async throws -> LocalPrefixRig {
        let prompts = RequestLog<LocalPrompt>()
        let script = ReplyScript()
        let registry = ModelRegistry()
        let base = PromptRecordingEngine(models: [withTools, withoutTools], prompts: prompts, script: script)
        registry.register(TextToolsEngine(wrapping: base, isEnabled: { true }))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let connection = OnlineSwitch()
        let tools = appToolRegistry()
        let vm = ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { tools.makeHost(approver: $0.approver ?? AllowsEveryCall(), context: $0) },
            isOnline: { connection.isOnline },
            skipsToolsOffline: { tools.skipsOffline($0) },
            webSearch: search)
        vm.choose(try #require(models.models.first { $0.id == model.id }))
        return LocalPrefixRig(vm: vm, prompts: prompts, script: script, connection: connection)
    }

    func send(_ text: String) async {
        vm.input = text
        await vm.send()?.value
    }

    func requests() throws -> [PrefixProbe.Request] {
        try prompts.entries.map { try PrefixProbe.Request(localSystem: $0.system, messages: $0.messages) }
    }
}

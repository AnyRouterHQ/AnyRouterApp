import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// Plays its replies in order, a title aside, and keeps each request it got.
private final class ThinkingScript: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String]
    private var asked: [ModelRequest] = []

    init(_ replies: [String]) { self.replies = replies }

    var titles: [ModelRequest] { all.filter { $0.prompt.system == TitleLogic.systemPrompt } }
    var requests: [ModelRequest] { all.filter { $0.prompt.system != TitleLogic.systemPrompt } }
    private var all: [ModelRequest] { lock.withLock { asked } }

    func next(_ request: ModelRequest) -> String {
        lock.withLock {
            asked.append(request)
            if request.prompt.system == TitleLogic.systemPrompt { return "A title" }
            return replies.isEmpty ? "done" : replies.removeFirst()
        }
    }
}

private struct ThinkingEngine: ModelProvider {
    let descriptor: ModelDescriptor
    let script: ThinkingScript
    let finish: String
    var source: ModelSource { descriptor.source }

    func availableModels() async throws -> [ModelDescriptor] { [descriptor] }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let text = script.next(request)
            return AsyncThrowingStream { continuation in
                continuation.yield(.text(text))
                continuation.yield(.finish(reason: finish))
                continuation.finish()
            }
        }
    }
}

private struct ReadNoteTool: BuiltInTool {
    let name = "read_note"
    let title = "Read note"
    let summary = "Reads a note."
    let description = "Reads a note."
    let schema: JSONSchema = #"{"type":"object"}"#
    let sideEffect = ToolSideEffect.read

    func run(_ arguments: JSONValue) async throws -> String { "milk" }
}

/// The Thinking switch from the chat to the request each engine gets.
@MainActor
struct ThinkingSwitchTests {
    private let local = ModelDescriptor(
        id: "gguf/unsloth/Qwen3-4B-GGUF/q4.gguf", source: .gguf, displayName: "Qwen 3 4B", contextLength: nil,
        capabilities: [.chat, .reasoning], sizeBytes: nil, isInstalled: true)

    private func chat(_ model: ModelDescriptor, replies: [String] = [], finish: String = "stop") async throws -> (vm: ChatViewModel, script: ThinkingScript) {
        let script = ThinkingScript(replies)
        let engine = ThinkingEngine(descriptor: model, script: script, finish: finish)
        let registry = ModelRegistry()
        registry.register(TextToolsEngine(wrapping: engine, isEnabled: { model.source == .gguf }, makeID: { "c1" }))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models,
            toolHost: { _ in AgentToolHost(builtIns: [ReadNoteTool()], search: nil, mcp: nil, approver: nil) })
        return (vm, script)
    }

    private func say(_ vm: ChatViewModel, _ text: String) async {
        vm.input = text
        await vm.send()?.value
        await vm.titleTask?.value
    }

    @Test func theReplyFollowsTheSwitchAndTheTitleDoesNot() async throws {
        let r = try await chat(thinkingCloudModel())
        r.vm.generatesTitles = true
        r.vm.setThinkingEnabled(true)
        await say(r.vm, "one")
        r.vm.setThinkingEnabled(false)
        await say(r.vm, "two")
        #expect(r.script.requests.map(\.settings.thinking) == [true, false])
        #expect(!r.script.titles.isEmpty)
        #expect(r.script.titles.filter { $0.settings.thinking }.isEmpty)
        let replies = r.vm.messages.filter { $0.role == .assistant }
        #expect(replies.map(\.thinkingWasOn) == [true, false])
        let events = ChatEvents.make(messages: r.vm.messages, compactions: [])
        #expect(events.before.values.flatMap { $0 }.map(\.kind) == [.thinking(on: false)])
    }

    @Test func aModelTheSwitchDoesNotChangeIsNotAskedAndTheChatDoesNotSayItThought() async throws {
        let r = try await chat(testModel())
        r.vm.setThinkingEnabled(true)
        await say(r.vm, "one")
        #expect(r.script.requests.map(\.settings.thinking) == [false])
        #expect(r.vm.messages.last?.thinkingWasOn == false)
    }

    @Test func aRunNobodyWatchesDoesNotThinkAndSaysNothingAboutIt() async throws {
        let r = try await chat(thinkingCloudModel())
        r.vm.setThinkingEnabled(true)
        r.vm.isUnattended = true
        await say(r.vm, "one")
        #expect(r.script.requests.map(\.settings.thinking) == [false])
        let reply = try #require(r.vm.messages.last)
        #expect(reply.role == .assistant && reply.thinkingWasOn == nil)
    }

    /// Each round of a tool run on the device opens a think block of its own. The rounds of the run keep it, as the model
    /// wrote it; the answer, and the next turn, do not.
    @Test func everyRoundsThinkingStaysOutOfTheAnswerAndOfTheNextTurn() async throws {
        let call = #"<tool_call>{"name": "read_note", "arguments": {}}</tool_call>"#
        let r = try await chat(local, replies: [
            "<think>\nI must read it.\n</think>\n\n" + call, "<think>\nIt says milk.\n</think>\n\nMilk.", "Sure.",
        ])
        r.vm.setThinkingEnabled(true)
        await say(r.vm, "Read the note")
        let reply = try #require(r.vm.messages.last)
        #expect(reply.toolSteps.compactMap(\.result?.text) == ["milk"])
        #expect(reply.content == "Milk.")
        #expect(reply.reasoning?.text == "\nI must read it.\n\nIt says milk.\n")
        #expect(r.script.requests.map(\.settings.thinking) == [true, true], "every round of the reply")
        #expect(r.script.requests.last?.prompt.messages.contains { $0.content.contains("I must read it.") } == true)

        await say(r.vm, "Thanks")
        let next = try #require(r.script.requests.last?.prompt.messages)
        #expect(next.contains { $0.content.contains(call) } && next.contains { $0.content == "Milk." })
        #expect(next.filter { $0.content.contains("think>") }.isEmpty)
    }

    /// The call is part of what the model wrote. Without it the next turn has a result that answers nothing.
    @Test func aCallWrittenInsideTheReasoningStaysWithItsResultInTheNextTurn() async throws {
        let call = #"<tool_call>{"name": "read_note", "arguments": {}}</tool_call>"#
        let r = try await chat(local, replies: ["<think>\nI must read it.\n" + call, "<think>\nMilk it is.\n</think>\n\nMilk.", "Sure."])
        r.vm.setThinkingEnabled(true)
        await say(r.vm, "Read the note")
        #expect(r.vm.messages.last?.toolSteps.count == 1 && r.vm.messages.last?.content == "Milk.")
        await say(r.vm, "Thanks")
        let next = try #require(r.script.requests.last?.prompt.messages)
        let asked = try #require(next.firstIndex { $0.role == .assistant && $0.content.contains(call) })
        #expect(next[asked + 1].content.contains("milk"), "the result follows its call")
        #expect(next.filter { $0.content.contains("Milk it is.") }.isEmpty)
    }

    /// The length limit counts the thinking too, so a reply can end before its answer. With the switch off nothing changes.
    @Test func aReplyThatUsedItsWholeLengthOnThinkingSaysSo() async throws {
        let onDevice = try await chat(local, replies: ["<think>\nHm"], finish: "length")
        onDevice.vm.setThinkingEnabled(true)
        await say(onDevice.vm, "one")
        let reply = try #require(onDevice.vm.messages.last)
        #expect(reply.failure?.kind == .thoughtTooLong)
        #expect(reply.content.isEmpty && reply.reasoning?.text == "\nHm")

        let hidden = try await chat(thinkingCloudModel(), replies: ["", ""], finish: "length")
        hidden.vm.setThinkingEnabled(true)
        await say(hidden.vm, "one")
        #expect(hidden.vm.messages.map(\.role) == [.user, .assistant], "the reply is not dropped")
        #expect(hidden.vm.messages.last?.failure?.kind == .thoughtTooLong)

        let off = try await chat(local, replies: ["<think>\nHm"], finish: "length")
        await say(off.vm, "one")
        #expect(off.vm.messages.last?.role == .assistant && off.vm.messages.last?.failure == nil)
    }

    @Test func aReplyWithThinkingOnGoesBackAsItsAnswerAlone() async throws {
        let raw = "<think>\nA color.\n</think>\n\nBlue."
        let r = try await chat(local, replies: [raw, raw])
        r.vm.setThinkingEnabled(true)
        await say(r.vm, "Name a color.")
        #expect(r.vm.messages.last?.content == "Blue." && r.vm.messages.last?.writtenText == nil)
        r.vm.setThinkingEnabled(false)
        await say(r.vm, "Another.")
        #expect(r.vm.messages.last?.writtenText == raw, "with the switch off a reply is kept as it was before")
    }
}

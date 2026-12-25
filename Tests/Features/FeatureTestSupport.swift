import Foundation
import SwiftData
@testable import AnyRouter

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raw = false
    var value: Bool {
        get { lock.withLock { raw } }
        set { lock.withLock { raw = newValue } }
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var raw = 0
    func next() -> Int { lock.withLock { raw += 1; return raw } }
}

final class ModelLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [String] = []
    var values: [String] { lock.withLock { raw } }
    func add(_ id: String) { lock.withLock { raw.append(id) } }
}

struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class ToolsRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [[String]?] = []
    var seen: [[String]?] { lock.withLock { raw } }
    func record(_ tools: (any ToolHost)?) { lock.withLock { raw.append(tools?.specs.map(\.name)) } }
}

final class MessagesRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [String] = []
    var lastTexts: [String] { lock.withLock { raw } }
    func record(_ messages: [ModelMessage]) { lock.withLock { raw.append(messages.last?.content ?? "") } }
}

final class SystemPromptRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [String?] = []
    var seen: [String?] { lock.withLock { raw } }
    func record(_ system: String?) { lock.withLock { raw.append(system) } }
}

struct StubToolHost: ToolHost {
    var specs: [ToolSpec] = [ToolSpec(name: "search", title: nil, description: "", schema: "{}", isReadOnly: true)]
    func execute(_ call: ToolCall) async -> ToolResult {
        ToolResult(callID: call.id, name: call.name, text: "", isError: false)
    }
}

func testModelWithTools() -> ModelDescriptor {
    ModelDescriptor(id: "apple/foundation", source: .apple, displayName: "tools", contextLength: nil,
                    capabilities: [.chat, .tools], sizeBytes: nil, isInstalled: true)
}

/// Engine that plays a script. `hangs` keeps the stream open after the chunks until it is cancelled.
struct ScriptedEngine: ModelProvider {
    var source: ModelSource = .apple
    var models: [ModelDescriptor] = [testModel()]
    var chunks: [String] = []
    var failure: String?
    var hangs = false
    var terminated = Flag()
    var calls = Counter()
    var usedModels = ModelLog()
    var numberedReplies = false
    var deltas: [ModelPart] = []
    var toolsSeen = ToolsRecorder()
    var messagesSeen = MessagesRecorder()
    var systemPromptsSeen = SystemPromptRecorder()

    func availableModels() async throws -> [ModelDescriptor] { models }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            toolsSeen.record(request.executor)
            messagesSeen.record(request.prompt.messages)
            systemPromptsSeen.record(request.prompt.system)
            let n = calls.next()
            let deltas = self.deltas
            usedModels.add(model.id)
            let chunks = numberedReplies ? ["reply \(n)"] : self.chunks
            let failure = self.failure
            let hangs = self.hangs
            let terminated = self.terminated
            return AsyncThrowingStream { continuation in
                let producer = Task {
                    for chunk in chunks { continuation.yield(.text(chunk)) }
                    for delta in deltas { continuation.yield(delta) }
                    if let failure {
                        continuation.finish(throwing: TestFailure(message: failure))
                    } else if !hangs {
                        continuation.yield(.finish(reason: "stop"))
                        continuation.finish()
                    }
                }
                continuation.onTermination = { _ in
                    terminated.value = true
                    producer.cancel()
                }
            }
        }
    }
}

func testModel(id: String = "apple/foundation", source: ModelSource = .apple, installed: Bool = true) -> ModelDescriptor {
    ModelDescriptor(id: id, source: source, displayName: id, contextLength: nil,
                    capabilities: [.chat], sizeBytes: nil, isInstalled: installed)
}

/// The person has agreed to send messages to AnyRouter's cloud models, because most tests are about what comes after.
func testDefaults(agreesToCloud: Bool = true) -> UserDefaults {
    let defaults = UserDefaults(suiteName: "anyrouter.tests.\(UUID().uuidString)")!
    if agreesToCloud { defaults.set(true, forKey: "settings.cloudSharingAccepted") }
    return defaults
}

@MainActor
func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<500 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

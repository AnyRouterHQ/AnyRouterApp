import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private struct CompactionEngineCall: Sendable {
    let isSummary: Bool
    let messages: [ModelMessage]
    let system: String?
}

private final class CompactionCallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [CompactionEngineCall] = []
    var calls: [CompactionEngineCall] { lock.withLock { raw } }
    func add(_ call: CompactionEngineCall) { lock.withLock { raw.append(call) } }
}

private struct CompactingEngine: ModelProvider {
    var source: ModelSource = .apple
    var model: ModelDescriptor
    var summary: String? = "They talked about actors."
    let log = CompactionCallLog()

    func availableModels() async throws -> [ModelDescriptor] { [model] }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let isSummary = request.prompt.system == CompactionLogic.summarizerPrompt
            log.add(CompactionEngineCall(isSummary: isSummary, messages: request.prompt.messages, system: request.prompt.system))
            let answer = isSummary ? summary : "Reply."
            return AsyncThrowingStream { continuation in
                if let answer {
                    continuation.yield(.text(answer))
                    continuation.yield(.finish(reason: "stop"))
                    continuation.finish()
                } else {
                    continuation.finish(throwing: TestFailure(message: "no summary"))
                }
            }
        }
    }
}

@MainActor
struct CompactionChatTests {
    private struct Rig {
        let vm: ChatViewModel
        let engine: CompactingEngine
    }

    private func rig(window: Int, summary: String? = "They talked about actors.") async throws -> Rig {
        let model = ModelDescriptor(
            id: "apple/foundation", source: .apple, displayName: "Apple", contextLength: window, capabilities: [.chat],
            sizeBytes: nil, isInstalled: true)
        let engine = CompactingEngine(model: model, summary: summary)
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models)
        return Rig(vm: vm, engine: engine)
    }

    private func say(_ vm: ChatViewModel, _ text: String) async {
        vm.input = text
        await vm.send()?.value
    }

    /// 64 tokens (TokenCountLogic), 68 with its role. A 1,300-token Apple window keeps 650 for the answer and compacts at
    /// 70% of the other 650, 455 (agent v2 U18). With the base prompt's 122 (U22), four questions and their replies stay
    /// under it (412) and a fifth reaches it (486).
    private let long = String(repeating: "word ", count: 38)
    private let smallWindow = 1_300

    @Test func compactingByHandFoldsTheOlderMessagesAndKeepsThemOnScreen() async throws {
        let r = try await rig(window: 8_192)
        for index in 1...4 { await say(r.vm, "Question \(index)") }
        #expect(r.vm.messages.count == 8)
        #expect(r.vm.canCompact)
        await r.vm.compactConversation()?.value
        let compaction = try #require(r.vm.compactions.first)
        #expect(compaction.summary == "They talked about actors.")
        #expect(compaction.droppedCount == 6 && compaction.readOutside == false)
        #expect(compaction.lastMessageID == r.vm.messages[5].id)
        #expect(r.vm.messages.count == 8, "nothing is deleted")
        #expect(r.vm.phase == .idle)
        #expect(!r.vm.isCompacting)
        #expect(r.vm.statusNote == nil)
    }

    @Test func afterACompactionTheNextRequestCarriesTheSummaryAndOnlyTheRecentMessages() async throws {
        let r = try await rig(window: 8_192)
        for index in 1...4 { await say(r.vm, "Question \(index)") }
        await r.vm.compactConversation()?.value
        await say(r.vm, "Question 5")
        let request = try #require(r.engine.log.calls.last)
        #expect(!request.isSummary)
        #expect(request.messages.count == 3)
        #expect(request.messages.map(\.content).dropFirst() == ["Reply.", "Question 5"])
        let first = try #require(request.messages.first?.content)
        #expect(first.hasPrefix(PromptAssembler.summaryHeading) && first.contains("They talked about actors.") && first.hasSuffix("Question 4"),
                "the summary goes with the first kept question")
        #expect(request.system?.contains("They talked about actors.") != true, "a compaction leaves the system message as it was")
    }

    @Test func undoDropsTheSummaryAndTheModelReadsTheMessagesAgain() async throws {
        let r = try await rig(window: 8_192)
        r.vm.undoCompaction()
        for _ in 1...4 { await say(r.vm, long) }
        let before = r.vm.contextFraction
        await r.vm.compactConversation()?.value
        let compaction = try #require(r.vm.compactions.first)
        #expect(compaction.usedBefore == before && compaction.usedAfter == r.vm.contextFraction)
        #expect(CompactionLogic.change(compaction) != nil, "the card can say what it freed")
        r.vm.undoCompaction()
        #expect(r.vm.compactions.isEmpty && r.vm.messages.count == 8)
        #expect(r.vm.contextFraction == before)
        #expect(r.vm.canCompact)
        await say(r.vm, "Question 5")
        let request = try #require(r.engine.log.calls.last)
        #expect(request.messages.count == 9)
        #expect(!request.messages.contains { $0.content.contains("They talked about actors.") })
    }

    @Test func onlyTheNewestCompactionIsUndone() async throws {
        let r = try await rig(window: 8_192)
        for index in 1...4 { await say(r.vm, "Question \(index)") }
        await r.vm.compactConversation()?.value
        let first = r.vm.compactions
        for index in 5...6 { await say(r.vm, "Question \(index)") }
        await r.vm.compactConversation()?.value
        #expect(r.vm.compactions.count == 2)
        r.vm.undoCompaction()
        #expect(r.vm.compactions == first, "the note before it applies again")
    }

    @Test func aChatTooShortToFoldHasNothingToCompact() async throws {
        let r = try await rig(window: 8_192)
        #expect(r.vm.compactions.isEmpty, "a chat that has no thread yet has no compactions")
        #expect(r.vm.compactConversation() == nil)
        #expect(!r.vm.canCompact)
        await say(r.vm, "Hi")
        #expect(r.vm.compactConversation() == nil)
    }

    @Test func aSummaryThatFailsLeavesTheChatAsItWasAndSaysSo() async throws {
        let r = try await rig(window: 8_192, summary: nil)
        for index in 1...4 { await say(r.vm, "Question \(index)") }
        await r.vm.compactConversation()?.value
        #expect(r.vm.compactions.isEmpty)
        #expect(r.vm.errorMessage == "Could not shorten the conversation.")
        #expect(r.vm.phase == .idle)
    }

    @Test func aChatFarFromFullIsNeverCompacted() async throws {
        let r = try await rig(window: smallWindow)
        for _ in 1...4 { await say(r.vm, long) }
        #expect(r.engine.log.calls.allSatisfy { !$0.isSummary })
        #expect(r.vm.compactions.isEmpty)
        #expect(!r.vm.compactsNext)
    }

    @Test func aChatThatFillsTheWindowIsShortenedBeforeTheReplyAndTheReplyStillComes() async throws {
        let r = try await rig(window: smallWindow)
        for _ in 1...4 { await say(r.vm, long) }
        await say(r.vm, long)
        let calls = r.engine.log.calls
        #expect(calls.filter(\.isSummary).count == 1)
        let chatCall = try #require(calls.last)
        #expect(!chatCall.isSummary, "the summary comes first, then the reply")
        let firstQuestion = try #require(chatCall.messages.first { $0.role == .user })
        #expect(firstQuestion.content.contains("They talked about actors."), "the summary goes with the first kept question")
        #expect(chatCall.system?.contains("They talked about actors.") != true)
        #expect(chatCall.messages.count == 4, "the four newest messages: the new question and the three before it")
        let compaction = try #require(r.vm.compactions.first)
        #expect(compaction.droppedCount == 5, "the five oldest fit the summarizer's half of the window")
        #expect(r.vm.messages.last?.content == "Reply.")
        #expect(r.vm.messages.count == 10)
        #expect(r.vm.compactionNote == nil)
    }

    @Test func ifTheSummaryFailsTheChatIsSentAsItIsWithANote() async throws {
        let r = try await rig(window: smallWindow, summary: nil)
        for _ in 1...5 { await say(r.vm, long) }
        let chatCall = try #require(r.engine.log.calls.last)
        #expect(!chatCall.isSummary)
        #expect(chatCall.messages.count == 9, "nothing was folded")
        #expect(r.vm.compactions.isEmpty)
        #expect(r.vm.compactionNote == "Could not shorten the conversation. It was sent as it is.")
        #expect(r.vm.compactsNext, "the chat says that the next answer tries again")
        #expect(r.vm.messages.last?.content == "Reply.")
    }
}

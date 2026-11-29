import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// One context budget for every trimmer (agent v2 U18).
struct ContextBudgetTests {
    private func model(_ source: ModelSource, context: Int?) -> ModelDescriptor {
        ModelDescriptor(
            id: "\(source)/m", source: source, displayName: "M", contextLength: context, capabilities: [.chat], sizeBytes: nil,
            isInstalled: true)
    }

    /// The answer keeps more room on a larger window, the request's own output cap when it sets one, and never more than
    /// half the window, so a small window still has room for the chat.
    @Test func theReserveIsTheAnswersRoom() {
        #expect(ContextBudget(window: 4096, onDevice: true).reserve == 700)
        #expect(ContextBudget(window: 8192, onDevice: true).reserve == 1024)
        #expect(ContextBudget(window: 8192, onDevice: true, maxOutput: 300).reserve == 300)
        #expect(ContextBudget(window: 4096, onDevice: true, maxOutput: 4096).reserve == 2048)
        #expect(ContextBudget(window: 1000, onDevice: true).reserve == 500)
        #expect(ContextBudget(window: 8192, onDevice: true).limit == 7168)
        #expect(ContextBudget(window: 128_000, onDevice: false).limit == 126_976)
    }

    /// A device model compacts at 70% of what the answer leaves; a cloud model at 80% of its window, and by 64k at the
    /// latest, because a long cloud prompt costs on every round.
    @Test func eachModelCompactsAtItsTrigger() {
        #expect(ContextBudget(window: 4096, onDevice: true).trigger == 2377)
        #expect(ContextBudget(window: 8192, onDevice: true).trigger == 5017)
        #expect(ContextBudget(window: 8192, onDevice: false).trigger == 6553)
        #expect(ContextBudget(window: 200_000, onDevice: false).trigger == 64_000)
    }

    /// The model's window decides: device sources are held to what the device runs, AnyRouter models are cloud, and a model
    /// that does not say its window has no budget, so it is never compacted by itself.
    @Test func aModelsBudgetComesFromItsWindow() throws {
        let apple = try #require(ContextBudget.of(model(.apple, context: 4096)))
        #expect(apple == ContextBudget(window: 4096, onDevice: true))
        let gguf = try #require(ContextBudget.of(model(.gguf, context: 131_072), maxOutput: 256))
        #expect(gguf == ContextBudget(window: FitPlanner.maxContext, onDevice: true, maxOutput: 256))
        let cloud = try #require(ContextBudget.of(model(.anyrouter, context: 200_000)))
        #expect(!cloud.onDevice)
        #expect(ContextBudget.of(model(.anyrouter, context: nil)) == nil)
    }
}

/// What the Apple engine got: is it the summary request, its system text and its messages.
private struct BudgetCall: Sendable {
    let isSummary: Bool
    let system: String?
    let messages: [ModelMessage]
}

private final class BudgetCallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var raw: [BudgetCall] = []
    var calls: [BudgetCall] { lock.withLock { raw } }
    func add(_ call: BudgetCall) { lock.withLock { raw.append(call) } }
}

/// Apple's on-device model with its 4,096-token window: a fixed summary for the summary request, and replies that take
/// turns in English and Vietnamese.
private struct BudgetEngine: ModelProvider {
    static let summary = "Họ nói về chuyến đi Đà Lạt, thời tiết, áo khoác và quán cà phê. The user wants short answers in metric units."
    static let replies = [
        "Pack a light jacket, good shoes and a rain cover. Most trails are open; the lake loop closes after heavy rain.",
        "Trời Đà Lạt sáng nay se lạnh, khoảng mười lăm độ. Bạn nên mang áo khoác mỏng và một chiếc ô nhỏ.",
    ]
    let source: ModelSource = .apple
    let model = ModelDescriptor(
        id: "apple/foundation", source: .apple, displayName: "Apple", contextLength: 4096, capabilities: [.chat], sizeBytes: nil,
        isInstalled: true)
    let log = BudgetCallLog()

    func availableModels() async throws -> [ModelDescriptor] { [model] }

    func model(for model: ModelDescriptor) -> any ChatModel {
        ScriptedModel(model) { request in
            let isSummary = request.prompt.system == CompactionLogic.summarizerPrompt
            log.add(BudgetCall(isSummary: isSummary, system: request.prompt.system, messages: request.prompt.messages))
            let answer = isSummary ? Self.summary : Self.replies[request.prompt.messages.count % 2]
            return AsyncThrowingStream { continuation in
                continuation.yield(.text(answer))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
        }
    }
}

/// Agent design E3: a long chat on Apple's 4,096-token window keeps working. It shrinks by summaries instead of failing.
@MainActor
struct LongChatBudgetTests {
    private func question(_ turn: Int) -> String {
        turn.isMultiple(of: 2)
            ? "Turn \(turn): what should I pack for three days in the mountains, and which trails are open this week?"
            : "Lượt \(turn): hôm nay thời tiết ở Đà Lạt thế nào, và tôi có nên mang theo áo khoác không?"
    }

    /// Tokens a request holds, by the counter the chat's compaction reads.
    private func tokens(_ call: BudgetCall) -> Int {
        call.messages.reduce(TokenCountLogic.estimate(call.system ?? "")) {
            $0 + TokenCountLogic.estimate($1) + PromptAssembler.perMessageTokens
        }
    }

    private func summaries(in call: BudgetCall) -> Int {
        call.messages.reduce(0) { $0 + $1.content.components(separatedBy: PromptAssembler.summaryHeading).count - 1 }
    }

    /// 200 turns in English and Vietnamese. Every request fits the window less the answer's reserve, each request carries
    /// at most one summary (a new compaction folds the last summary into the next one), and a send asks for at most one
    /// summary before its reply. The chat compacts many times, so the rolled summary is what keeps it going.
    @Test func twoHundredMixedTurnsFitApplesWindowWithOneRollingSummary() async throws {
        let engine = BudgetEngine()
        let registry = ModelRegistry()
        registry.register(engine)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models)
        let budget = try #require(ContextBudget.of(engine.model))
        var summariesPerSend: [Int] = []
        for turn in 0..<200 {
            let before = engine.log.calls.count
            vm.input = question(turn)
            await vm.send()?.value
            summariesPerSend.append(engine.log.calls.dropFirst(before).filter(\.isSummary).count)
        }
        let calls = engine.log.calls
        #expect(vm.messages.count == 400)
        #expect(vm.messages.last?.role == .assistant)
        #expect(vm.messages.allSatisfy { $0.failure == nil })
        #expect(summariesPerSend.allSatisfy { $0 <= 1 }, "one summary at most before a reply")
        #expect(vm.compactions.count >= 5, "the chat compacted again and again: \(vm.compactions.count)")
        #expect(vm.compactions.count == calls.filter(\.isSummary).count)
        for (index, call) in calls.enumerated() {
            #expect(tokens(call) <= budget.limit, "request \(index) holds \(tokens(call)) tokens, over \(budget.limit)")
            if !call.isSummary { #expect(summaries(in: call) <= 1, "request \(index) carries more than one summary") }
        }
        let rolled = calls.filter(\.isSummary).dropFirst()
        #expect(rolled.allSatisfy { $0.messages.first?.content.hasPrefix("Summary so far:") == true }, "each summary extends the last one")
    }
}

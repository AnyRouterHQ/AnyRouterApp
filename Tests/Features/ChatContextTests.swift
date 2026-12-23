import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct ChatContextTests {
    private final class ToolLog {
        /// What a reply was given, and what the Context sheet counted.
        var offered: [[String]] = []
        var counted: [[String]] = []
    }

    private struct Rig {
        let vm: ChatViewModel
        let model: ModelDescriptor
        let models: ModelStore
        let settings: AppSettings
        let log: ToolLog
        let container: ModelContainer
    }

    private let notes = ChatAttachment(
        id: UUID(), kind: .text, filename: "notes.txt", utType: "public.plain-text", byteCount: 1, relativePath: "notes.txt",
        extractedText: String(repeating: "word ", count: 200))

    private func rig(source: ModelSource = .apple, window: Int? = 8_192, saved: Bool = true, listed: Bool = true) async throws -> Rig {
        let model = ModelDescriptor(
            id: "m/one", source: source, displayName: "One", contextLength: window, capabilities: [.chat, .tools], sizeBytes: nil,
            isInstalled: true)
        let container = try ModelContainer.anyRouter(inMemory: true)
        let context = ModelContext(container)
        var thread: ThreadRecord?
        if saved {
            let record = ThreadRecord()
            context.insert(record)
            record.modelID = model.id
            let question = MessageRecord(role: .user, content: "Read it")
            let answer = MessageRecord(role: .assistant, content: "I did.")
            question.createdAt -= 2
            answer.createdAt -= 1
            for message in [question, answer] {
                context.insert(message)
                message.thread = record
            }
            question.attachments = [notes]
            thread = record
        }
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(source: source, models: [model], chunks: ["ok"]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        if listed { await models.refresh() }
        let settings = AppSettings(defaults: testDefaults())
        settings.useMemory = true
        let log = ToolLog()
        let vm = ChatViewModel(
            thread: thread, context: context, registry: registry, settings: settings, models: models,
            toolHost: { toolContext in
                log.offered.append(toolContext.memoryTools.map(\.name))
                return StubToolHost()
            },
            toolSpecs: { toolContext in
                log.counted.append(toolContext.memoryTools.map(\.name))
                return StubToolHost().specs
            })
        return Rig(vm: vm, model: model, models: models, settings: settings, log: log, container: container)
    }

    private func share(_ part: ContextUse.Part, of vm: ChatViewModel) -> ContextUse.Share? {
        vm.contextUse?.shares.first { $0.part == part }
    }

    @Test func aChatWithoutMessagesHasNoContextYet() async throws {
        let r = try await rig(saved: false)
        #expect(r.vm.contextUse == nil && r.vm.contextFraction == nil)
        r.vm.input = "Hi"
        await r.vm.send()?.value
        #expect(share(.messages, of: r.vm)?.count == 2)
        let fraction = try #require(r.vm.contextFraction)
        #expect(fraction > 0)
    }

    /// At launch the last chat opens before the device models are listed.
    @Test func aChatOpenedBeforeItsModelIsListedGetsItsContextLater() async throws {
        let r = try await rig(listed: false)
        #expect(r.vm.contextUse == nil)
        await r.models.refresh()
        r.vm.refreshContext()
        #expect(share(.messages, of: r.vm)?.count == 2)
        #expect(r.vm.contextFraction != nil)
    }

    @Test func takingAFileOutKeepsItInTheChatAndOutOfTheRequest() async throws {
        let r = try await rig()
        let thread = try #require(r.vm.thread)
        let item = try #require(r.vm.contextUse?.items.first)
        let before = try #require(r.vm.contextFraction)
        #expect(item.title == "notes.txt")

        r.vm.takeOut(item)
        #expect(thread.leftOut == [notes.id.uuidString])
        #expect(r.vm.messages[0].attachments == [notes], "the chat still shows it")
        #expect(r.vm.turns(of: thread, for: r.model)[0].attachments.isEmpty)
        #expect(ChatViewModel.toolContext(for: thread).attachments.isEmpty, "a tool cannot read it either")
        #expect(!ChatViewModel.toolContext(for: thread).userTexts.contains { $0.contains("word") })
        let after = try #require(r.vm.contextFraction)
        #expect(after < before)

        let out = try #require(r.vm.contextUse?.items.first)
        #expect(out.isLeftOut)
        r.vm.putBack(out)
        #expect(thread.leftOut.isEmpty)
        #expect(r.vm.turns(of: thread, for: r.model)[0].attachments == [notes])
        #expect(ChatViewModel.toolContext(for: thread).attachments == [notes])
        #expect(r.vm.contextFraction == before)
    }

    @Test func theSwitchesOfTheChatChangeWhatIsCounted() async throws {
        let r = try await rig()
        #expect(share(.tools, of: r.vm)?.count == 1)
        r.vm.setToolsEnabled(false)
        #expect(share(.tools, of: r.vm) == ContextUse.Share(part: .tools, tokens: 0, count: 0))
        r.vm.setMemoryOff(true)
        #expect(share(.memory, of: r.vm) == ContextUse.Share(part: .memory, tokens: 0, count: 0))
        r.vm.setMemoryOff(false)
        #expect(share(.memory, of: r.vm) == nil, "nothing is remembered yet")
        r.vm.setChatInstructions("Answer in French.")
        #expect(share(.instructions, of: r.vm)?.count == 1)
    }

    /// The sheet must count the tools that a reply gets: the same ones, in the same order.
    @Test func aCloudChatCountsTheToolsThatItsReplyGets() async throws {
        let r = try await rig(source: .anyrouter, window: 200_000)
        r.settings.cloudSharingAccepted = true
        r.vm.input = "Go on"
        await r.vm.send()?.value
        let offered = try #require(r.log.offered.last)
        #expect(offered.contains(SkillLogic.readSkillName))
        #expect(r.log.counted.last == offered)
        #expect(share(.tools, of: r.vm)?.count == 1)
    }

    @Test func withoutAWindowThereAreSizesAndNoShareOfIt() async throws {
        let r = try await rig(window: nil)
        #expect(r.vm.contextUse?.window == nil && r.vm.contextFraction == nil)
        #expect(!r.vm.compactsNext)
    }
}

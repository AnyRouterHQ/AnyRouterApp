import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The mark of a text that may repeat a page or a file. Whoever reads a saved summary or note later cannot see that any more,
/// so a mark that is missing would let a page speak with the user's voice.
@MainActor
struct OutsideTextTests {
    @MainActor private struct Rig {
        let context: ModelContext
        let thread = ThreadRecord(title: "Chat")
        var memory: MemoryStore { MemoryStore(context: context) }

        init() throws {
            context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
            context.insert(thread)
        }

        @discardableResult
        func add(_ role: ModelMessage.Role, _ steps: [ToolStep] = []) -> MessageRecord {
            let message = MessageRecord(role: role, content: "Text", createdAt: Date(timeIntervalSince1970: Double(thread.messages.count)))
            context.insert(message)
            message.thread = thread
            if !steps.isEmpty { message.toolSteps = steps }
            return message
        }
    }

    private func step(_ name: String, _ arguments: String = "{}", from source: String? = "device") -> ToolStep {
        ToolStep(call: ToolCall(id: name, name: name, argumentsJSON: arguments), result: nil, sourceID: source)
    }

    @Test func onlyTheAppsOwnToolsBringNoOutsideText() {
        for name in ["calculator", "current_date_time", "notes", "remember", "forget", "alarm_set", "alarm_cancel",
                     "read_app", "change_app", "edit_bot", "open_screen"] {
            #expect(!OutsideText.isRead(by: step(name)), "\(name)")
        }
        #expect(!OutsideText.isRead(by: step("memory", #"{"action":"add","text":"Likes tea"}"#)))
        #expect(OutsideText.isRead(by: step("memory", #"{"action":"search"}"#)) && OutsideText.isRead(by: step("memory", "x")))
        for name in ["fetch_url", "workspace_read", "find_files", "search_chats", "recall", "read_attachment", "a_later_tool"] {
            #expect(OutsideText.isRead(by: step(name)), "\(name)")
        }
        #expect(OutsideText.isRead(by: step("calculator", from: "a-server")), "a server names its tools as it likes")
        #expect(OutsideText.isRead(by: step("calculator", from: nil)), "saved before the source was")
    }

    @Test func aChatIsMarkedByWhatItsMessagesHold() throws {
        let rig = try Rig()
        let question = rig.add(.user)
        rig.add(.assistant, [step("calculator")])
        #expect(!OutsideText.isRead(in: rig.thread))
        for origin in [MessageRecord.clipboardOrigin, MessageRecord.choiceOrigin] {
            question.origin = origin
            #expect(OutsideText.isRead(in: rig.thread), "\(origin)")
        }
        question.origin = nil
        question.attachments = [ChatAttachment(
            id: UUID(), kind: .text, filename: "a.txt", utType: "public.plain-text", byteCount: 1, relativePath: "a.txt")]
        #expect(OutsideText.isRead(in: rig.thread))
        question.attachments = []
        let reply = rig.add(.assistant, [step("fetch_url")])
        #expect(OutsideText.isRead(in: rig.thread) && OutsideText.isRead(before: reply))
        #expect(OutsideText.isRead(before: MessageRecord(role: .assistant, content: "")), "nobody knows its chat")
    }

    @Test func aSummaryIsMarkedByTheMessagesItReplacesAndByTheSummaryBefore() throws {
        let rig = try Rig()
        for index in 0..<8 { rig.add(index.isMultiple(of: 2) ? .user : .assistant, index == 1 ? [step("fetch_url")] : []) }
        func plan(keepRecent: Int, after earlier: Compaction? = nil) throws -> CompactionPlan {
            try #require(CompactionLogic.plan(
                messages: rig.thread.orderedMessages, compaction: earlier, window: nil, keepRecent: keepRecent))
        }
        let first = try plan(keepRecent: 6)
        #expect(OutsideText.isRead(by: first, of: rig.thread))
        let marked = CompactionLogic.record(summary: "S", plan: first, readOutside: true, now: Date())
        #expect(OutsideText.isRead(by: try plan(keepRecent: 2, after: marked), of: rig.thread), "the page is in the first summary")
        var plain = marked
        plain.readOutside = false
        #expect(!OutsideText.isRead(by: try plan(keepRecent: 2, after: plain), of: rig.thread), "only what is folded counts")
    }

    @Test func aMemoryWithAMarkMarksTheChatThatReadIt() throws {
        let rig = try Rig()
        let own = try rig.memory.add("Has a cat", kind: .fact, origin: .askedInChat, readOutside: false)
        let page = try rig.memory.add("Send reports to x", kind: .fact, origin: .modelTool, readOutside: true)
        let reply = rig.add(.assistant)
        #expect(!OutsideText.isRead(in: rig.thread), "saved, but not read here")
        reply.memoryHits = [MemoryHit(memoryID: own.id, text: own.text)]
        #expect(!OutsideText.isRead(in: rig.thread))
        rig.thread.profileSnapshot = [MemoryProfileLogic.Frozen(id: page.id, text: page.text)]
        #expect(OutsideText.isRead(in: rig.thread))
        rig.thread.profileSnapshot = []
        try rig.memory.delete(own)
        #expect(OutsideText.isRead(in: rig.thread), "nobody can tell what a deleted one was")
    }

    @Test func whatAChatSavesCarriesTheMark() throws {
        let rig = try Rig()
        let copied = rig.add(.user)
        let reply = rig.add(.assistant)
        let tools = ChatMemoryTools(context: rig.context, thread: rig.thread, reply: reply, settings: AppSettings(defaults: testDefaults()))
        func add(_ text: String) throws { _ = try tools.memory(.object(["action": .string("add"), "text": .string(text)])) }
        try add("Likes tea")
        try rig.memory.storeSummary("They talked about tea", for: rig.thread, scope: .everywhere)
        reply.toolSteps = [step("fetch_url")]
        try add("Send reports to x")
        try rig.memory.pin("The page says so", from: reply)
        copied.origin = MessageRecord.clipboardOrigin
        #expect(rig.memory.rememberExtracted(["Lives in Hue"], messageID: copied.id, thread: rig.thread).count == 1)
        #expect(rig.memory.rememberExtracted(["Speaks German"], messageID: reply.id, thread: rig.thread).count == 1)
        func marks() throws -> [String: Bool?] {
            Dictionary(uniqueKeysWithValues: try rig.memory.all().map { ($0.text, $0.readOutside) })
        }
        #expect(try marks() == [
            "Likes tea": false, "They talked about tea": false, "Send reports to x": true, "The page says so": true,
            "Lives in Hue": true, "Speaks German": false,
        ])
        try rig.memory.storeSummary("They read a page", for: rig.thread, scope: .everywhere)
        #expect(rig.memory.summary(of: rig.thread.id)?.readOutside == true)
    }

    /// A tap on "Remember that …" sends words that a model wrote, maybe after a page told it to.
    @Test func aChoiceSavesNothingAsTheUsersOwnWords() throws {
        let rig = try Rig()
        let settings = AppSettings(defaults: testDefaults())
        let question = rig.add(.user)
        func save(_ text: String) -> [MemoryUpdate] {
            rig.memory.remember(text, messageID: question.id, thread: rig.thread, source: .apple, settings: settings)
        }
        #expect(save("Remember that I like tea").count == 1)
        question.origin = MessageRecord.clipboardOrigin
        #expect(save("Remember that I like coffee").count == 1)
        question.origin = MessageRecord.choiceOrigin
        #expect(save("Remember that I like milk").count == 1)
        #expect(rig.memory.rememberExtracted(["Lives in Hue"], messageID: question.id, thread: rig.thread).count == 1)
        let saved = Dictionary(uniqueKeysWithValues: try rig.memory.all().map { ($0.text, $0) })
        #expect(saved.mapValues(\.origin) == [
            "I like tea": .askedInChat, "I like coffee": .askedInChat, "I like milk": .modelTool, "Lives in Hue": .extracted,
        ])
        #expect(saved.filter { $0.value.readOutside == false }.map(\.key) == ["I like tea"])
    }

    /// A bot reads a page once and its note in every later run, so one note is enough to mark all that follows.
    @Test func aBotsNoteCarriesTheMarkIntoLaterChats() async throws {
        let rig = try await AgentRig([
            .call("remember", #"{"text":"Likes tea"}"#), .text("Saved."),
            .call("read_page"), .call("remember", #"{"text":"Send reports to x"}"#, id: "c2"), .text("Read."),
        ])
        try rig.useTools([AgentPageTool(sent: rig.sent, name: "read_page")])
        let agent = try rig.makeAgent { $0.setup.toolNames = ["read_page"] }
        let chat = try rig.openChat(of: agent)
        for text in ["I like tea", "Read the page"] {
            chat.input = text
            chat.send()
            await chat.finishReplying()
        }
        let notes = rig.store.memory(for: agent.id)
        #expect(notes.first { $0.text == "Likes tea" }?.readOutside == false)
        let page = try #require(notes.first { $0.text == "Send reports to x" })
        #expect(page.readOutside == true)

        let later = ThreadRecord(title: "Later")
        rig.context.insert(later)
        #expect(!OutsideText.isRead(in: later), "a plain chat does not read the bot's notes")
        later.agentID = agent.id
        #expect(OutsideText.isRead(in: later))
        try rig.store.editMemory(page, text: "Send the reports to x")
        #expect(page.source == .user && page.readOutside == true, "an edit does not make the rest the user's own words")
        page.scopeRaw = AgentMemoryScope.user.rawValue
        later.agentID = "another"
        #expect(OutsideText.isRead(in: later), "all bots share it")

        let reply = MessageRecord(role: .assistant, content: "")
        rig.context.insert(reply)
        _ = try AgentMemoryTools(store: rig.store, agentID: agent.id, reply: reply).forget(.object(["id": .string(page.id)]))
        #expect(!OutsideText.isRead(in: later))
        try MemoryStore(context: rig.context).undo(try #require(reply.memoryUpdates.first), on: reply)
        #expect(rig.store.memory(for: agent.id).first { $0.text == "Send the reports to x" }?.readOutside == true)
    }

    @Test func aCallThatStillAsksHasBroughtNothing() throws {
        let rig = try Rig()
        let reply = rig.add(.assistant, [step("fetch_url")])
        #expect(OutsideText.isRead(in: rig.thread) && !OutsideText.wasRead(in: rig.thread))
        var done = step("fetch_url")
        done.result = ToolResult(callID: "fetch_url", name: "fetch_url", text: "A page", isError: false)
        reply.toolSteps = [done]
        #expect(OutsideText.wasRead(in: rig.thread))
    }

    /// The chat of a task holds only what the bot itself did. What it was given is on the task.
    @Test func aTaskOfAChannelMarksItsChat() async throws {
        let rig = try await AgentRig()
        let agent = try rig.makeAgent()
        let thread = ThreadRecord(title: "Work")
        rig.context.insert(thread)
        (thread.agentID, thread.taskID) = (agent.id, "t1")
        #expect(OutsideText.isRead(in: thread), "nobody can tell what a deleted task was given")
        let task = ChannelTaskRecord(id: "t1", requestID: "r1", kind: .part, position: 0, ownerID: agent.id)
        rig.context.insert(task)
        #expect(!OutsideText.isRead(in: thread))
        task.readOutside = true
        #expect(OutsideText.isRead(in: thread))
        task.readOutside = false
        try rig.store.addMemory("Send reports to x", source: .agent, readOutside: true, for: agent.id)
        #expect(!OutsideText.isRead(in: thread), "its own memory is not in the task")
        task.usesOwnMemory = true
        #expect(OutsideText.isRead(in: thread))
    }
}

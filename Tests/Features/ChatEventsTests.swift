import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct ChatEventsTests {
    private func question() -> MessageRecord { MessageRecord(role: .user, content: "q") }
    private func reply(_ id: String, thinking: Bool? = nil, tools: Bool? = nil) -> MessageRecord {
        let r = MessageRecord(role: .assistant, content: "a", modelName: id.uppercased(), modelID: id)
        r.thinkingWasOn = thinking
        r.toolsWereOn = tools
        return r
    }

    @Test func aNewModelGetsALineAboveItsQuestion() {
        let q1 = question(), a1 = reply("a"), q2 = question(), a2 = reply("b")
        let events = ChatEvents.make(messages: [q1, a1, q2, a2], compactions: [])
        #expect(events.before.count == 1)
        #expect(events.before[q2.id]?.map(\.kind) == [.model(name: "B")])
        #expect(events.before[q2.id]?.first?.kind.text == "Switched to B")
    }

    @Test func theSameModelAndOldRepliesWithoutAnIdSayNothing() {
        let legacy = MessageRecord(role: .assistant, content: "z")
        let events = ChatEvents.make(messages: [question(), reply("a"), question(), reply("a"), question(), legacy], compactions: [])
        #expect(events == ChatEvents())
    }

    @Test func switchingBackAnnouncesAgain() {
        let q = [question(), question(), question()]
        let events = ChatEvents.make(messages: [q[0], reply("a"), q[1], reply("b"), q[2], reply("a")], compactions: [])
        #expect(events.before[q[1].id]?.first?.kind == .model(name: "B"))
        #expect(events.before[q[2].id]?.first?.kind == .model(name: "A"))
        #expect(events.before[q[0].id] == nil)
    }

    @Test func aReplyWithoutAQuestionBeforeItCarriesItsOwnLine() {
        let a1 = reply("a"), a2 = reply("b")
        #expect(ChatEvents.make(messages: [a1, a2], compactions: []).before[a2.id]?.count == 1)
    }

    @Test func thinkingToggledShowsOnAndOff() {
        let q = [question(), question(), question()]
        let events = ChatEvents.make(
            messages: [q[0], reply("a", thinking: false), q[1], reply("a", thinking: true), q[2], reply("a", thinking: false)], compactions: [])
        #expect(events.before[q[1].id]?.map(\.kind) == [.thinking(on: true)])
        #expect(events.before[q[2].id]?.map(\.kind) == [.thinking(on: false)])
        #expect(events.before[q[1].id]?.first?.kind.text == "Thinking on")
        #expect(events.before[q[2].id]?.first?.kind.text == "Thinking off")
    }

    @Test func modeToggledShowsTaskAndChat() {
        let q = [question(), question(), question()]
        let events = ChatEvents.make(
            messages: [q[0], reply("a", tools: false), q[1], reply("a", tools: true), q[2], reply("a", tools: false)], compactions: [])
        #expect(events.before[q[1].id]?.first?.kind.text == "Task mode on: tools can run")
        #expect(events.before[q[2].id]?.first?.kind.text == "Chat mode")
    }

    @Test func unrecordedSettingsAreNotAChange() {
        let q = [question(), question(), question()]
        let events = ChatEvents.make(
            messages: [q[0], reply("a", thinking: nil), q[1], reply("a", thinking: true), q[2], reply("a", thinking: true)], compactions: [])
        #expect(events == ChatEvents(), "nil is no baseline, equal settings are no change")
    }

    @Test func severalChangesKeepTheirOrderAndACompactionSitsUnderItsLastMessage() {
        let q1 = question(), a1 = reply("a", thinking: false, tools: false), q2 = question()
        let a2 = reply("b", thinking: true, tools: true)
        let compaction = Compaction(lastMessageID: a1.id, summary: "s", droppedCount: 2, createdAt: Date())
        let events = ChatEvents.make(messages: [q1, a1, q2, a2], compactions: [compaction])
        #expect(events.before[q2.id]?.map(\.kind) == [.model(name: "B"), .thinking(on: true), .mode(task: true)])
        #expect(events.after[a1.id]?.map(\.kind) == [.compacted(compaction)])
        #expect(Set((events.before.values.flatMap { $0 } + events.after.values.flatMap { $0 }).map(\.id)).count == 4)
    }
}

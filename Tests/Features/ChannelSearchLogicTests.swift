import Foundation
import Testing
@testable import AnyRouter

struct ChannelSearchLogicTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aBlankQueryFindsNothing() {
        let results = ChannelSearchLogic.results(query: "  ", chats: [], tasks: [], artifacts: [], bots: [])
        #expect(results.isEmpty)
    }

    @Test func oneQueryFindsChatsTasksArtifactsAndBots() {
        let thread = ThreadRecord(title: "Trip ideas for Lisbon")
        let chat = ThreadSearchLogic.Hit(thread: thread, snippet: nil)
        let task = AgentTaskItem(
            id: "t", target: .task("t"), agentID: "a", botName: "Scout", title: "Lunch", state: .review,
            detail: "Lisbon menus", date: now)
        let other = AgentTaskItem(
            id: "o", target: .task("o"), agentID: "a", botName: "Scout", title: "Packing", state: .done, date: now)
        let artifact = ArtifactListItem(origin: .local(UUID()), title: "Lisbon plan", kind: .page, updatedAt: now, visibility: nil)
        let bot = AgentInstanceRecord(id: "a", name: "Lisbon guide")
        let otherBot = AgentInstanceRecord(id: "b", name: "Morning news")

        let results = ChannelSearchLogic.results(
            query: "lisbon", chats: [chat], tasks: [task, other], artifacts: [artifact], bots: [bot, otherBot])
        #expect(results.chats == [thread.id])
        #expect(results.tasks == ["t"])
        #expect(results.artifacts == [artifact.id])
        #expect(results.bots == ["a"])
        #expect(!results.isEmpty)
    }

    @Test func matchingFoldsCaseAndDiacriticsAndLooksAtTheBotName() {
        let task = AgentTaskItem(
            id: "t", target: .task("t"), agentID: "a", botName: "Đà Nẵng", title: "Packing", state: .done, date: now)
        let results = ChannelSearchLogic.results(query: "da nang", chats: [], tasks: [task], artifacts: [], bots: [])
        #expect(results.tasks == ["t"])
    }
}

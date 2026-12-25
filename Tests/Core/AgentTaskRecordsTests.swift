import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct AgentTaskRecordsTests {
    @Test func aTaskIsStoredAndReadBack() throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let task = AgentTaskRecord(agentID: "a", title: "Lunch")
        #expect(task.steps.isEmpty && task.flag == nil)
        task.steps = [AgentTaskStep(title: "Find places", isDone: true), AgentTaskStep(title: "Compare", isDone: false)]
        task.flag = .question
        context.insert(task)
        try context.save()
        let kept = try #require(try context.fetch(FetchDescriptor<AgentTaskRecord>()).first)
        #expect(kept.steps.map(\.title) == ["Find places", "Compare"] && kept.steps.map(\.isDone) == [true, false])
        #expect(kept.flag == .question)
        kept.steps = []
        kept.flag = nil
        #expect(kept.stepsJSON == nil && kept.flagRaw == nil)
    }

    @Test func aFlagOfANewerVersionIsNone() {
        let task = AgentTaskRecord(agentID: "a", title: "Lunch")
        (task.flagRaw, task.stepsJSON) = ("vote", Data("?".utf8))
        #expect(task.flag == nil && task.steps.isEmpty)
    }
}

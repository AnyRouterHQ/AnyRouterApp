import Foundation
import SwiftData

/// `-ARDemoCards YES`: a chat with one good card of each kind, for screenshots and UI tests.
enum DemoCards {
    static let threadTitle = "Four days in Lisbon"

    private static let trains = """
        Trains from Porto to Lisbon, Friday
        Alfa Pendular, leaves 9:30, 2 h 50 min, from €26
        Intercidades, leaves 9:39, 3 h 10 min, from €20
        Regional, leaves 10:05, 4 h 55 min, from €18
        """

    private static let turns: [(question: String, answer: String)] = [
        ("What should I pack for Lisbon?", """
            Four things are easy to forget:

            ```card
            {"kind":"checklist","title":"Pack for Lisbon","items":[{"text":"Passport","done":true},"Train tickets","Light jacket","Charger"]}
            ```
            """),
        ("Which trains go there on Friday?", """
            The **Alfa Pendular** is the fastest.

            ```card
            {"kind":"table","title":"Trains on Friday","source":"fetch_url","columns":["Train","Takes","From"],\
            "rows":[["Alfa Pendular","2 h 50 min","€26"],["Intercidades","3 h 10 min","€20"],["Regional","4 h 55 min","€18"]]}
            ```
            """),
        ("Book one for me", """
            ```card
            {"kind":"choice","question":"Which train?","options":[{"title":"Morning train, 9:30","detail":"2 h 50 min, €26","suggested":true},\
            {"title":"Slower train, 9:39","detail":"3 h 10 min, €20"}]}
            ```
            """),
    ]

    @MainActor
    static func insertThread(in context: ModelContext, at now: Date) {
        guard UserDefaults.standard.bool(forKey: "ARDemoCards") else { return }
        let thread = ThreadRecord(title: threadTitle, createdAt: now.addingTimeInterval(240), modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        for (index, turn) in turns.enumerated() {
            let start = thread.createdAt.addingTimeInterval(Double(index * 60))
            let question = MessageRecord(role: .user, content: turn.question, createdAt: start)
            let answer = MessageRecord(
                role: .assistant, content: turn.answer, createdAt: start.addingTimeInterval(20),
                modelName: "Claude Sonnet 4.6", modelID: "anyrouter/anthropic/claude-sonnet-4-6")
            for message in [question, answer] {
                context.insert(message)
                message.thread = thread
            }
            guard turn.answer.contains(#""source""#) else { continue }
            let call = ToolCall(id: "demo-cards-\(index)", name: "fetch_url", argumentsJSON: #"{"url":"https://trains.example.com/friday"}"#)
            answer.toolSteps = [ToolStep(call: call, result: ToolResult(callID: call.id, name: call.name, text: trains, isError: false))]
        }
    }
}

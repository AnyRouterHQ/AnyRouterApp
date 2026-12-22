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

    private static let news = """
        Title: The old tram 28 gets new cars
        URL: https://news.example.com/tram-28
        Highlights:
        The first new cars run in spring.

        Title: Tiles museum opens until ten on Fridays
        URL: https://times.example.org/tiles
        Highlights:
        The longer hours start this week.

        Title: More ferries across the river
        URL: https://post.example.net/ferries
        Highlights:
        One leaves every ten minutes.
        """

    static let turns: [(question: String, answer: String)] = [
        ("Plan four days in Lisbon for two, under €500", """
            Here is a plan that leaves some money over.

            ```card
            {"kind":"figures","items":[{"value":"€412","label":"for two","change":"€88 left"},{"value":"4","label":"days"},\
            {"value":"9:30","label":"train on Fri"}]}
            ```

            ```card
            {"kind":"timeline","title":"Four days in Lisbon","entries":[\
            {"when":"Fri","title":"Train from Porto","detail":"Leaves 9:30","amount":"€52"},\
            {"when":"Sat","title":"Alfama, tiles museum","detail":"Dinner in Graça","amount":"€74"},\
            {"when":"Sun","title":"Sintra","detail":"Palace at 10:30","amount":"€96"},\
            {"when":"Mon","title":"Market, train back","detail":"Leaves 16:09","amount":"€62"},\
            {"title":"Three nights in Graça","amount":"€128"}]}
            ```
            """),
        ("I ran 12, 18, 15, 21 and 24 km in the last five weeks. Am I ready to walk the hills?", """
            Yes. You run twice as far as five weeks ago.

            ```card
            {"kind":"chart","title":"Your runs","unit":"km","points":[{"label":"Week 1","value":12},{"label":"Week 2","value":18},\
            {"label":"Week 3","value":15},{"label":"Week 4","value":21},{"label":"Week 5","value":24}]}
            ```
            """),
        ("Write to Alex about the train", """
            ```card
            {"kind":"draft","title":"Message for Alex","text":"Hi Alex, we take the 9:30 train on Friday and stay in Graça. See you at the station at 9!"}
            ```
            """),
        ("Any news about Lisbon?", """
            Three stories from today:

            ```card
            {"kind":"digest","items":["https://news.example.com/tram-28","https://times.example.org/tiles","https://post.example.net/ferries"]}
            ```
            """),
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
            let id = "demo-cards-\(index)"
            let call: ToolCall
            if turn.answer.contains(#""digest""#) {
                call = ToolCall(id: id, name: "web_search", argumentsJSON: #"{"query":"Lisbon news"}"#)
            } else if turn.answer.contains(#""source""#) {
                call = ToolCall(id: id, name: "fetch_url", argumentsJSON: #"{"url":"https://trains.example.com/friday"}"#)
            } else {
                continue
            }
            let text = call.name == "web_search" ? news : trains
            answer.toolSteps = [ToolStep(call: call, result: ToolResult(callID: id, name: call.name, text: text, isError: false))]
        }
    }
}

import Foundation
import SwiftData

/// `-ARDemoArtifacts YES`: a chat whose reply made a small page with `create_artifact`, for the artifact card and viewer
/// UI tests and screenshots. The files are written to the app's artifacts folder with fixed ids on every launch.
enum DemoArtifacts {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "ARDemoArtifacts") }
    static let threadTitle = "Tip calculator page"
    static let pageID = UUID(uuidString: "00000000-0000-0000-0000-0000000A4701") ?? UUID()

    private static let page = """
        <!doctype html>
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Tip calculator</title><link rel="stylesheet" href="style.css"></head>
        <body><h1>Tip calculator</h1>
        <p>Bill: <input id="bill" type="number" value="40"></p>
        <p id="tip">Tip: 6.00</p>
        <script src="app.js"></script></body></html>
        """
    private static let style = "body { font: -apple-system-body; margin: 24px; } h1 { font-size: 28px; }"
    private static let script = """
        const bill = document.getElementById("bill");
        bill.oninput = () => { document.getElementById("tip").textContent = "Tip: " + (bill.value * 0.15).toFixed(2); };
        """

    @MainActor
    static func insertThread(in context: ModelContext, at now: Date, files: ArtifactFiles = .shared) {
        let pageFiles = ["index.html": page, "style.css": style, "app.js": script]
        for (path, text) in pageFiles { try? files.write(text, to: path, in: pageID) }
        let thread = ThreadRecord(title: threadTitle, createdAt: now.addingTimeInterval(180), modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let question = MessageRecord(role: .user, content: "Make me a small tip calculator page.", createdAt: thread.createdAt)
        let answer = MessageRecord(role: .assistant, content: "Here is a tip calculator. Type a bill and it shows a 15% tip.",
                                   createdAt: thread.createdAt.addingTimeInterval(20),
                                   modelName: "Claude Sonnet 4.6", modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(question)
        context.insert(answer)
        question.thread = thread
        answer.thread = thread
        let record = ArtifactRecord(localID: pageID, title: "Tip calculator", entryPath: "index.html",
                                    filePaths: pageFiles.keys.sorted(), createdAt: answer.createdAt)
        context.insert(record)
        record.message = answer
        let call = ToolCall(id: "demo-artifact-1", name: ArtifactToolLogic.createName, argumentsJSON: #"{"title":"Tip calculator","entry_path":"index.html"}"#)
        let text = ArtifactToolLogic.reply(id: pageID, title: record.title, kind: record.kind, files: pageFiles.count, revision: 1)
        answer.toolSteps = [ToolStep(call: call, result: ToolResult(callID: call.id, name: call.name, text: text, isError: false))]
    }
}

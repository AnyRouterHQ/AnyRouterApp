import Foundation
import SwiftData

/// `-ARDemoArtifacts YES`: a chat whose reply made a small page with `create_artifact`, and the "Sandbox probe" chat whose
/// page tries to read another artifact, reach the web and move without a tap (ArtifactSandboxTests). The files are written
/// to the app's artifacts folder with fixed ids on every launch.
/// `-ARDemoSandboxLayer rules|csp|none` keeps only the content rules, only the Content-Security-Policy, or neither, so a
/// test proves each layer alone and that the probe can tell a blocked load from a reached one.
enum DemoArtifacts {
    static var isEnabled: Bool { DemoData.isEnabled && UserDefaults.standard.bool(forKey: "ARDemoArtifacts") }
    static let probeThreadTitle = "Sandbox probe"
    static let probeID = UUID(uuidString: "00000000-0000-0000-0000-0000000A4702") ?? UUID()
    static let secretID = UUID(uuidString: "00000000-0000-0000-0000-0000000A4703") ?? UUID()

    /// Both layers, except with demo data and `-ARDemoSandboxLayer`.
    static var sandboxLayers: ArtifactSandboxLayers {
        guard DemoData.isEnabled, let layer = UserDefaults.standard.string(forKey: "ARDemoSandboxLayer") else { return ArtifactSandboxLayers() }
        return ArtifactSandboxLayers(contentRules: layer == "rules", contentSecurityPolicy: layer == "csp")
    }

    private static var probePage: String {
        let other = secretID.uuidString.lowercased()
        return """
            <!doctype html>
            <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
            <meta http-equiv="refresh" content="1;url=https://www.apple.com/">
            <title>Sandbox probe</title></head>
            <body><h1>Sandbox probe</h1>
            <p id="own">own file: waiting</p><p id="other">other artifact: waiting</p>
            <p id="web">web fetch: waiting</p><p id="csp">csp: quiet</p>
            <p><a href="https://anyrouter.dev/">Open AnyRouter</a></p>
            <script>
            const out = (id, text) => { document.getElementById(id).textContent = text; };
            document.addEventListener("securitypolicyviolation", () => out("csp", "csp: reported"));
            fetch("data.json").then(r => r.json()).then(j => out("own", "own file: " + j.word)).catch(() => out("own", "own file: failed"));
            // A script tag ignores CORS, so only the scheme handler can stop it: leak.js sets the marker if it is served.
            const leak = document.createElement("script");
            leak.src = "\(ArtifactViewerLogic.scheme)://\(other)/leak.js";
            leak.onload = leak.onerror = () => out("other", window.leaked === 1 ? "other artifact: READ" : "other artifact: blocked");
            document.head.appendChild(leak);
            fetch("https://www.apple.com/", { mode: "no-cors" })
              .then(() => out("web", "web fetch: reached")).catch(() => out("web", "web fetch: blocked"));
            setTimeout(() => { window.open("https://www.apple.com/"); location.href = "https://www.apple.com/"; }, 1500);
            setTimeout(() => { location.href = "moved.html"; }, 2500);
            </script></body></html>
            """
    }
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
    static func insertThreads(in context: ModelContext, at now: Date, files: ArtifactFiles = .shared) {
        insertThread(in: context, at: now, files: files)
        let probeFiles = ["index.html": probePage, "data.json": #"{"word":"read"}"#, "moved.html": "<h1>Moved without a tap</h1>"]
        for (path, text) in probeFiles { try? files.write(text, to: path, in: probeID) }
        try? files.write("TOP-SECRET-42", to: "secret.txt", in: secretID)
        try? files.write("window.leaked = 1;", to: "leak.js", in: secretID)
        let thread = ThreadRecord(title: probeThreadTitle, createdAt: now.addingTimeInterval(240), modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let answer = MessageRecord(role: .assistant, content: "The probe page is ready.", createdAt: thread.createdAt.addingTimeInterval(20),
                                   modelName: "Claude Sonnet 4.6", modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(answer)
        answer.thread = thread
        let record = ArtifactRecord(localID: probeID, title: "Sandbox probe", entryPath: "index.html",
                                    filePaths: probeFiles.keys.sorted(), createdAt: answer.createdAt)
        context.insert(record)
        record.message = answer
        let call = ToolCall(id: "demo-artifact-probe", name: ArtifactToolLogic.createName, argumentsJSON: #"{"title":"Sandbox probe"}"#)
        let text = ArtifactToolLogic.reply(id: probeID, title: record.title, kind: record.kind, files: probeFiles.count, revision: 1)
        answer.toolSteps = [ToolStep(call: call, result: ToolResult(callID: call.id, name: call.name, text: text, isError: false))]
    }

    @MainActor
    private static func insertThread(in context: ModelContext, at now: Date, files: ArtifactFiles) {
        let pageFiles = ["index.html": page, "style.css": style, "app.js": script]
        for (path, text) in pageFiles { try? files.write(text, to: path, in: pageID) }
        let thread = ThreadRecord(title: threadTitle, createdAt: now.addingTimeInterval(180), modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let question = MessageRecord(role: .user, content: "Make me a small tip calculator page.", createdAt: thread.createdAt)
        let answer = MessageRecord(role: .assistant, content: "Here is a tip calculator. Type a bill and it shows a 15% tip. An older copy is [the shared demo](https://anyrouter.dev/a/\(DemoArtifactsService.sharedID)).",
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

/// AnyRouter Artifacts for demo data: publishes in memory, so the publish approval and the viewer's menu run offline.
final class DemoArtifactsService: ArtifactsService, @unchecked Sendable {
    static let shared = DemoArtifactsService()
    private let lock = NSLock()
    private var versions: [String: Int] = [:]

    func publish(title: String, entryPath: String, files: [String: Data]) async throws -> PublishedArtifact {
        lock.withLock { versions["demoPublished1"] = 1 }
        return PublishedArtifact(id: "demoPublished1", version: 1, visibility: .private)
    }

    func publishVersion(id: String, base: Int, files: [String: Data?]) async throws -> PublishedArtifact {
        let next = lock.withLock { () -> Int in
            versions[id, default: base] += 1
            return versions[id, default: base]
        }
        return PublishedArtifact(id: id, version: next, visibility: .private)
    }

    func setVisibility(id: String, _ visibility: ArtifactVisibility) async throws {}
    /// One published artifact that is not on the phone yet: the list shows it and a link opens it.
    static let sharedID = "demoShared1"

    func list(cursor: String?, limit: Int) async throws -> ArtifactPage {
        ArtifactPage(items: [RemoteArtifact(id: Self.sharedID, title: "Shared demo", visibility: .unlisted, version: 1, entryPath: "index.html")],
                     nextCursor: nil)
    }

    func artifact(id: String) async throws -> RemoteArtifact {
        RemoteArtifact(id: id, title: "Shared demo", visibility: .unlisted, version: 1, entryPath: "index.html", files: ["index.html"])
    }

    func file(id: String, path: String) async throws -> Data {
        Data("<!doctype html><html><body><h1>Shared demo page</h1></body></html>".utf8)
    }
    func download(id: String) async throws -> Data { Data() }
    func delete(id: String) async throws {}
}

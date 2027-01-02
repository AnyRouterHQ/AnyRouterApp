import Foundation
import Observation
import SwiftData
import UIKit

/// Offline sample data for screenshots and UI tests. Active only with the launch argument `-ARDemoData YES`.
/// Optional flags: `-ARDemoParts YES` (a reply with reasoning, tools, files, a subagent and a compacted history), `-ARDemoSources YES` (a markdown reply that cites five pages), `-ARReplyTextStep -2...3`, `-ARReplyFont serif|rounded`, `-ARDemoSignedOut YES`, `-ARDemoTools YES` (a thread with a web search step), `-ARAppearance light|dark`.
/// `-ARDemoOnboarding YES`: a first launch where nothing can answer (signed out, no Apple Intelligence, no downloaded model).
/// `-ARDemoKeepSettings YES` keeps settings from the previous launch, to test persistence.
/// `-ARDemoMemories YES` seeds a few memories for Settings > Memory.
/// `-ARDemoOffCatalog YES` puts a model the catalog dropped and an unfinished download in On-Device Models and Storage.
/// `-ARDemoAwaySeconds N` records a trip to the background N seconds before launch.
/// `-ARDemoApproval YES`: the demo cloud engine asks for one external tool (`send_note`) in its first round and answers with
/// the tool's result in the second, so a UI test can leave a run waiting for approval and relaunch the app.
/// `-ARDemoAppControl YES`: the demo cloud engine changes the app when asked: "text" makes the text larger, "model" picks another
/// model for the chat, "sign out" names the account. Any other question gets the usual reply.
enum DemoData {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "ARDemoData") }
    private static var signedOut: Bool { UserDefaults.standard.bool(forKey: "ARDemoSignedOut") }
    private static var onboarding: Bool { UserDefaults.standard.bool(forKey: "ARDemoOnboarding") }

    // Performance fixtures (UITests/PerformanceTests.swift). All off unless the argument is given.
    /// `-ARDemoLongThread 200`: one extra thread with that many messages, opened at launch.
    private static var longThreadMessages: Int { UserDefaults.standard.integer(forKey: "ARDemoLongThread") }
    /// `-ARDemoManyModels 500`: that many extra cloud models.
    private static var extraModels: Int { UserDefaults.standard.integer(forKey: "ARDemoManyModels") }
    /// `-ARDemoCloudDelay 5`: seconds before the cloud engine returns its model list.
    private static var cloudDelay: Int { UserDefaults.standard.integer(forKey: "ARDemoCloudDelay") }
    /// `-ARDemoStream 1000@50`: every demo reply streams that many tokens at that many per second.
    static var stream: (tokens: Int, perSecond: Int)? {
        guard let raw = UserDefaults.standard.string(forKey: "ARDemoStream") else { return nil }
        let parts = raw.split(separator: "@").compactMap { Int($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
        return (parts[0], parts[1])
    }

    /// Fixed id so the shell can open the long thread without tapping through the sidebar.
    private static let longThreadID = UUID(uuidString: "00000000-0000-0000-0000-00000000A11C") ?? UUID()
    static var initialThreadID: UUID? { isEnabled && longThreadMessages > 0 ? longThreadID : nil }
    private static var tools: Bool { UserDefaults.standard.bool(forKey: "ARDemoTools") }
    private static var approval: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoApproval") }

    private static var appControl: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoAppControl") }

    /// With `-ARDemoApproval YES` a chat's tools include `send_note`, a tool that asks every time.
    static func addingApprovalTool(to context: ToolContext) -> ToolContext {
        guard approval else { return context }
        var withTool = context
        withTool.memoryTools.append(DemoSendNoteTool())
        return withTool
    }
    private static var sources: Bool { UserDefaults.standard.bool(forKey: "ARDemoSources") }
    private static var parts: Bool { UserDefaults.standard.bool(forKey: "ARDemoParts") }
    /// `-ARDemoArtifactChat YES`: a chat whose reply made the demo notes artifact, for the card under the reply.
    private static var artifactChat: Bool { UserDefaults.standard.bool(forKey: "ARDemoArtifactChat") }

    static let demoSearchResult = "Swift 7 adds typed throws everywhere and faster builds."

    /// `-ARDemoAttachFile YES` stages a small text file under the composer, so the UI test can see the chip
    /// without driving the system file picker.
    /// `-ARDemoPickerMedium YES`: the model picker opens at its medium height, for screenshots of that detent.
    static var opensPickerAtMedium: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoPickerMedium") }
    static var attachesSampleFile: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoAttachFile") }

    /// `-ARDemoDecisionPhoto YES` puts a drawn receipt (or a stop sign, in the Traffic sign app) in a decision's photo row:
    /// the Simulator has no camera.
    static var addsDecisionPhoto: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoDecisionPhoto") }

    static func decisionPhoto(for appID: String?) -> Data {
        appID == "traffic-sign" ? stopSignPhoto() : receiptPhoto()
    }

    static func stopSignPhoto() -> Data {
        let size = CGSize(width: 600, height: 800)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(red: 0.62, green: 0.78, blue: 0.92, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 285, y: 400, width: 30, height: 400))
            let center = CGPoint(x: 300, y: 300)
            func octagon(_ radius: CGFloat) -> UIBezierPath {
                let path = UIBezierPath()
                for corner in 0..<8 {
                    let angle = CGFloat.pi / 8 + CGFloat(corner) * .pi / 4
                    let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                    if corner == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.close()
                return path
            }
            UIColor.white.setFill()
            octagon(220).fill()
            UIColor(red: 0.78, green: 0.06, blue: 0.1, alpha: 1).setFill()
            octagon(205).fill()
            let word = NSAttributedString(string: "STOP", attributes: [
                .font: UIFont.systemFont(ofSize: 120, weight: .heavy), .foregroundColor: UIColor.white,
            ])
            let box = word.size()
            word.draw(at: CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2))
        }
    }

    static func receiptPhoto() -> Data {
        let size = CGSize(width: 600, height: 800)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(white: 0.82, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fill(CGRect(x: 70, y: 40, width: 460, height: 720))
            let lines = ["CORNER CAFE", "2 flat white   7.00", "1 croissant    2.40", "TOTAL          9.40", "Client meeting"]
            for (index, line) in lines.enumerated() {
                line.draw(at: CGPoint(x: 100, y: 90 + index * 70), withAttributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .regular), .foregroundColor: UIColor.black,
                ])
            }
        }
    }

    /// `-ARDemoClipboard YES` makes the chat offer the clipboard row, so the screenshot test can capture it.
    static var offersClipboard: Bool { isEnabled && UserDefaults.standard.bool(forKey: "ARDemoClipboard") }

    static var pasteboard: any PasteboardProbe {
        if offersClipboard { return DemoPasteboard() }
        if isEnabled { return EmptyPasteboard() }
        return SystemPasteboard()
    }

    /// `-ARDemoStore fresh` keeps the demo chats in a file, emptied at this launch; `keep` opens that file again, so a
    /// UI test can relaunch the app and find its chat. Without it the store is in memory.
    static var keepsStore: Bool { UserDefaults.standard.string(forKey: "ARDemoStore") == "keep" }
    private static func demoStoreURL() throws -> URL? {
        guard let mode = UserDefaults.standard.string(forKey: "ARDemoStore") else { return nil }
        let folder = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "demo-chats.store")
        if mode == "fresh" {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        return url
    }

    /// `-ARDemoFail rateLimited`, `offline`, `credits`, `contextTooLong` or `localLoadFailed`: every reply fails with that engine error.
    static var replyError: (any Error)? {
        switch UserDefaults.standard.string(forKey: "ARDemoFail") {
        case "rateLimited": return AnyRouterError.http(status: 429, message: "Rate limit exceeded for this model. Retry in 20 s.")
        case "offline": return URLError(.notConnectedToInternet)
        case "credits": return AnyRouterError.http(status: 402, message: "Insufficient credits: 0.00 left.")
        case "contextTooLong": return GGUFError.promptTooLong(tokens: 9_000, limit: 4_096)
        case "localLoadFailed":
            return GGUFError.loadFailed(name: "Qwen3-0.6B-Q4_K_M", reason: "llama_model_load_from_file_impl: failed to load model from file")
        default: return nil
        }
    }

    static func sampleAttachmentURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "notes.txt")
        try? Data("Pick up the keys.\nCall the bank on Monday.\n".utf8).write(to: url)
        return url
    }

    @MainActor
    static func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer.anyRouter(inMemory: true, storeURL: try demoStoreURL())
        let context = container.mainContext
        // A kept store already holds the chats of the last launch.
        if try context.fetchCount(FetchDescriptor<ThreadRecord>()) > 0 { return container }
        let now = Date()
        let threads: [(String, Bool, String, [(ModelMessage.Role, String)])] = [
            ("Explain Swift actors", false, "anyrouter/anthropic/claude-sonnet-4-6", [
                (.user, "Explain Swift actors in a few lines, with a small example."),
                (.assistant, markdownAnswer),
            ]),
            ("Trip ideas for Lisbon", true, "apple/foundation", [
                (.user, "Give me a relaxed 3 day plan for Lisbon."),
                (.assistant, "Start with Alfama on foot, then take tram 28 in the evening. Day two: Belem and a pastel de nata. Day three: a day trip to Sintra."),
            ]),
            ("Summarize meeting notes", false, "gguf/unsloth/Qwen3.5-0.8B-GGUF/Qwen3.5-0.8B-Q4_K_M.gguf", [
                (.user, "Summarize these notes in three bullets."),
                (.assistant, "Launch moves to Friday. Design review is done. Two bugs are left in onboarding."),
            ]),
            ("Rust or Go for a CLI?", false, "anyrouter/openai/gpt-5", [
                (.user, "Rust or Go for a small CLI tool?"),
                (.assistant, "Go gets you a single binary fast. Rust gives tighter control and smaller binaries. For a small tool, pick the one your team knows."),
            ]),
            ("Dinner with chickpeas", false, "apple/foundation", [
                (.user, "What can I cook with chickpeas and spinach?"),
                (.assistant, "Chana saag: simmer chickpeas with spinach, garlic, cumin and tomatoes. Serve with rice."),
            ]),
        ]
        for (index, item) in threads.enumerated() {
            let created = now.addingTimeInterval(-Double(index) * 3600 * 5)
            let thread = ThreadRecord(title: item.0, createdAt: created, isPinned: item.1 && !noPins, modelID: item.2)
            context.insert(thread)
            for (offset, message) in item.3.enumerated() {
                let record = MessageRecord(role: message.0, content: message.1,
                                           createdAt: created.addingTimeInterval(Double(offset) * 20))
                context.insert(record)
                record.thread = thread
            }
        }
        insertSwitchThread(in: context, at: now)
        insertArtifacts(in: context, at: now)
        insertAgents(in: context, at: now)
        insertChannel(in: context, at: now)
        insertTasks(in: context, at: now)
        if artifactChat { insertArtifactThread(in: context, at: now) }
        if tools { insertToolThread(in: context, at: now) }
        if sources { insertSourcesThread(in: context, at: now) }
        if parts { insertPartsThread(in: context, at: now) }
        DemoCards.insertThread(in: context, at: now)
        if longThreadMessages > 0 { insertLongThread(into: context, now: now) }
        if memories { try insertMemories(in: context) }
        try context.save()
        return container
    }

    /// `-ARDemoNoPins YES`: no demo chat is pinned, for the sidebar without a Pinned section.
    private static var noPins: Bool { UserDefaults.standard.bool(forKey: "ARDemoNoPins") }

    /// `-ARDemoMemories YES`: a few memories for the Settings > Memory screenshots.
    private static var memories: Bool { UserDefaults.standard.bool(forKey: "ARDemoMemories") }

    @MainActor
    private static func insertMemories(in context: ModelContext) throws {
        let store = MemoryStore(context: context)
        let lisbon = try context.fetch(FetchDescriptor<ThreadRecord>()).first { $0.title == "Trip ideas for Lisbon" }
        let now = Date()
        try store.add("My name is Lan.", kind: .profile, now: now.addingTimeInterval(-50))
        try store.add("I live in Ho Chi Minh City.", kind: .profile, now: now.addingTimeInterval(-40))
        try store.add("Short answers. Reply in Vietnamese when I write in Vietnamese.", kind: .preference, now: now.addingTimeInterval(-30))
        try store.add("I am allergic to peanuts.", kind: .note, now: now.addingTimeInterval(-20))
        try store.add("My dog is called Mochi.", kind: .fact, origin: .askedInChat, now: now.addingTimeInterval(-10))
        try store.add("A relaxed 3 day plan for Lisbon: Alfama, Belem, Sintra.", kind: .chatSummary, origin: .extracted,
                      scope: .deviceOnly, sourceThreadID: lisbon?.id, now: now)
    }

    static let pageArtifactID = UUID(uuidString: "00000000-0000-0000-0000-0000000A27F1") ?? UUID()
    static let notesArtifactID = UUID(uuidString: "00000000-0000-0000-0000-0000000A27F2") ?? UUID()
    /// The AnyRouter id of the published demo page: the same row on the device and in the published list.
    static let publishedArtifactID = "demoLisbonPlan01"

    private static let artifactPage = """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Lisbon in three days</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: -apple-system-body; margin: 24px; }
        </style>
        </head>
        <body>
        <h1>Lisbon in three days</h1>
        <ol>
        <li>Alfama on foot, then tram 28 in the evening.</li>
        <li>Belem and a pastel de nata.</li>
        <li>A day trip to Sintra.</li>
        </ol>
        </body>
        </html>
        """

    private static let artifactNotes = """
        # Launch notes

        - Launch moves to Friday.
        - Design review is done.
        - Two bugs are left in onboarding.
        """

    @MainActor
    private static func insertArtifacts(in context: ModelContext, at now: Date) {
        let files = ArtifactFiles.shared
        let page = ArtifactRecord(
            localID: pageArtifactID, title: "Lisbon in three days", entryPath: "index.html", filePaths: ["index.html"],
            createdAt: now.addingTimeInterval(-7_200))
        page.remoteID = publishedArtifactID
        page.remoteVersion = 1
        page.visibility = .unlisted
        let notes = ArtifactRecord(
            localID: notesArtifactID, title: "Launch notes", entryPath: "notes.md", filePaths: ["notes.md"],
            createdAt: now.addingTimeInterval(-86_400))
        try? files.write(artifactPage, to: page.entryPath, in: page.localID)
        try? files.write(artifactNotes, to: notes.entryPath, in: notes.localID)
        context.insert(page)
        context.insert(notes)
    }

    static let artifactThreadTitle = "Notes for the launch"
    /// What a publish answers in a demo run. Nothing is sent.
    static let publishedArtifact = PublishedArtifact(id: "demoLaunchNotes04", version: 1, visibility: .private)

    @MainActor
    private static func insertArtifactThread(in context: ModelContext, at now: Date) {
        let thread = ThreadRecord(title: artifactThreadTitle, createdAt: now.addingTimeInterval(90),
                                  modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let question = MessageRecord(role: .user, content: "Write up the launch notes as a document.", createdAt: thread.createdAt)
        let answer = MessageRecord(role: .assistant, content: "The notes are ready. Open them from the card below.",
                                   createdAt: thread.createdAt.addingTimeInterval(20))
        context.insert(question)
        context.insert(answer)
        question.thread = thread
        answer.thread = thread
        let call = ToolCall(id: "demo-artifact", name: ArtifactToolLogic.createName,
                            argumentsJSON: #"{"title":"Launch notes","entry_path":"notes.md"}"#)
        let text = ArtifactToolLogic.reply(id: notesArtifactID, title: "Launch notes", kind: .markdown, files: 1, revision: 1)
        answer.toolSteps = [ToolStep(call: call, result: ToolResult(callID: call.id, name: call.name, text: text, isError: false))]
    }

    /// The page a demo run shows for an artifact on AnyRouter: a `data:` address, so nothing is fetched.
    static func artifactPreviewURL(_ id: String) -> URL {
        let title = remoteArtifacts().first { $0.id == id }?.title ?? "Artifact"
        let page = """
            <!doctype html><html lang="en"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <style>body { font: -apple-system-body; margin: 24px; }</style></head>
            <body><h1>\(title)</h1><p>Drawn by AnyRouter's viewer.</p></body></html>
            """
        return URL(string: "data:text/html;base64," + Data(page.utf8).base64EncodedString()) ?? URL(filePath: "/")
    }

    static func remoteArtifacts() -> [RemoteArtifact] {
        let now = Date()
        return [
            RemoteArtifact(id: publishedArtifactID, title: "Lisbon in three days", kind: .page, visibility: .unlisted,
                           updatedAt: now.addingTimeInterval(-7_200)),
            RemoteArtifact(id: "demoPriceSheet02", title: "Model price sheet", kind: .sheet, visibility: .public,
                           updatedAt: now.addingTimeInterval(-3 * 86_400)),
            RemoteArtifact(id: "demoChecklist03", title: "Launch checklist", kind: .document, visibility: .private,
                           updatedAt: now.addingTimeInterval(-9 * 86_400)),
        ]
    }

    static let switchThreadTitle = "Switch models in a chat"

    @MainActor
    private static func insertSwitchThread(in context: ModelContext, at now: Date) {
        let created = now.addingTimeInterval(-60)
        let thread = ThreadRecord(title: switchThreadTitle, createdAt: created, modelID: "anyrouter/openai/gpt-5")
        context.insert(thread)
        func add(_ role: ModelMessage.Role, _ text: String, at offset: Double, name: String? = nil, id: String? = nil,
                 metadata: ResponseMetadata? = nil) {
            let record = MessageRecord(role: role, content: text, createdAt: created.addingTimeInterval(offset),
                                       modelName: name, modelID: id)
            record.metadata = metadata
            context.insert(record)
            record.thread = thread
        }
        add(.user, "Suggest a name for a small router app.", at: 0)
        add(.assistant, "How about Waypoint? Short, clear, and it says what a router does.", at: 5,
            name: "AnyRouter", id: "anyrouter/anyrouter/auto",
            metadata: ResponseMetadata(
                requestID: "req_demo01", servedModelID: "nvidia/nemotron-3.5-bolt-e4b",
                servedModelName: "Nemotron 3.5 Bolt E4B", provider: "NVIDIA", costUSD: 0, promptTokens: 18,
                completionTokens: 41, upstreamLatencyMs: 640, ttftMs: 600, totalMs: 2100))
        add(.user, "Give me three more, more playful.", at: 10)
        add(.assistant, "Hopscotch, Postmark, Zigzag.", at: 15, name: "GPT-5", id: "anyrouter/openai/gpt-5",
            metadata: ResponseMetadata(
                requestID: "req_demo02", servedModelID: "openai/gpt-5", servedModelName: "GPT-5", provider: "OpenAI",
                costUSD: Decimal(string: "0.0004"), promptTokens: 74, completionTokens: 12, cachedTokens: 40,
                upstreamLatencyMs: 880, ttftMs: 700, totalMs: 1300))
        add(.user, "And one that runs on this phone?", at: 20)
        add(.assistant, "Pocketpost. It never leaves the device.", at: 25, name: "Gemma 4 E2B", id: "gguf/demo/gemma-4-e2b.gguf",
            metadata: ResponseMetadata(
                servedModelID: "gguf/demo/gemma-4-e2b.gguf", servedModelName: "Gemma 4 E2B", provider: "On device",
                costUSD: 0, promptTokens: 20, completionTokens: 60, ttftMs: 500, totalMs: 3500))
    }

    @MainActor
    static func sampleReply() -> MessageRecord {
        let record = MessageRecord(
            role: .assistant, content: "A router sends each message to the model that suits it best.",
            modelName: "GPT-5", modelID: "anyrouter/openai/gpt-5")
        record.metadata = ResponseMetadata(
            requestID: "req_preview", servedModelID: "openai/gpt-5", servedModelName: "GPT-5", provider: "OpenAI",
            costUSD: Decimal(string: "0.0004"), promptTokens: 74, completionTokens: 12, cachedTokens: 40,
            upstreamLatencyMs: 880, ttftMs: 700, totalMs: 1300)
        return record
    }

    static let partsThreadTitle = "Reply parts"

    @MainActor
    private static func demoAttachments(forThread id: UUID) -> [ChatAttachment] {
        let store = AttachmentStore.shared
        let size = CGSize(width: 600, height: 400)
        let photo = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.systemTeal.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 80, y: 60, width: 280, height: 280))
            UIColor.systemYellow.setFill()
            context.fill(CGRect(x: 380, y: 140, width: 140, height: 140))
        }
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let document = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let text = "Swift actors\n\nAn actor protects its own mutable state: one task runs inside it at a time."
            (text as NSString).draw(
                in: CGRect(x: 48, y: 48, width: 516, height: 300), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }
        var result: [ChatAttachment] = []
        for (name, type, kind, data, ext) in [
            ("diagram.jpg", "public.jpeg", ChatAttachment.Kind.image, photo, "jpg"),
            ("Actors.pdf", "com.adobe.pdf", ChatAttachment.Kind.pdf, document, "pdf"),
        ] {
            let attachmentID = UUID()
            guard let path = try? store.write(data, id: attachmentID, fileExtension: ext, folder: id.uuidString) else { continue }
            result.append(ChatAttachment(
                id: attachmentID, kind: kind, filename: name, utType: type, byteCount: Int64(data.count), relativePath: path))
        }
        return result
    }

    @MainActor
    private static func insertPartsThread(in context: ModelContext, at now: Date) {
        let thread = ThreadRecord(title: partsThreadTitle, createdAt: now.addingTimeInterval(180),
                                  modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        var older: [MessageRecord] = []
        for (offset, line) in [
            (ModelMessage.Role.user, "What is structured concurrency?"),
            (.assistant, "Tasks that start and end inside one scope, so no work is left running by accident."),
            (.user, "And what is an actor?"),
            (.assistant, "A type that protects its own mutable state: one task runs inside it at a time."),
        ].enumerated() {
            let record = MessageRecord(role: line.0, content: line.1, createdAt: thread.createdAt.addingTimeInterval(Double(offset - 8)))
            context.insert(record)
            record.thread = thread
            older.append(record)
        }
        if let last = older.last {
            thread.compactions = [Compaction(
                lastMessageID: last.id,
                summary: "The reader asked what structured concurrency and actors are. Structured concurrency keeps tasks inside one scope. An actor guards its mutable state so only one task runs in it at a time.",
                droppedCount: older.count, createdAt: thread.createdAt.addingTimeInterval(-1))]
        }
        let question = MessageRecord(role: .user, content: "Why do Swift actors need await?", createdAt: thread.createdAt)
        let answer = MessageRecord(
            role: .assistant,
            content: "An actor runs one task at a time, so a call from outside may have to **wait its turn**. `await` marks that wait.",
            createdAt: thread.createdAt.addingTimeInterval(20),
            modelName: "Claude Sonnet 4.6", modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        answer.metadata = ResponseMetadata(
            requestID: "req_parts", servedModelID: "anthropic/claude-sonnet-4-6", servedModelName: "Claude Sonnet 4.6",
            provider: "Anthropic", costUSD: Decimal(string: "0.0123"), promptTokens: 1210, completionTokens: 188,
            upstreamLatencyMs: 900, ttftMs: 900, totalMs: 14_000)
        answer.attachments = demoAttachments(forThread: thread.id)
        answer.reasoning = ReasoningTrace(
            text: """
            The question is about isolation. An actor serializes access to its state.
            A caller outside the actor cannot touch the state directly, so the call is asynchronous.
            That is why the compiler asks for await: the call is a suspension point.
            I will check the Swift documentation and then answer in two sentences.
            """,
            durationMs: 12_000)
        context.insert(question)
        context.insert(answer)
        question.thread = thread
        answer.thread = thread
        func step(_ id: String, _ name: String, _ arguments: String, _ result: String) -> ToolStep {
            let call = ToolCall(id: id, name: name, argumentsJSON: arguments)
            return ToolStep(call: call, result: ToolResult(callID: id, name: name, text: result, isError: false))
        }
        var subagent = step(
            "demo-parts-5", SubagentLogic.toolName,
            #"{"title":"Research","model":"anthropic/claude-haiku-4.5","task":"Find two sources on actor isolation."}"#,
            "Two sources agree: calls into an actor from outside are asynchronous because the actor handles one at a time.")
        subagent.children = [
            step("demo-parts-5a", "web_search_exa", #"{"query":"actor isolation"}"#, demoSourcesResult),
            step("demo-parts-5b", "fetch_url", #"{"url":"https://blog.example.net/strict-concurrency"}"#, "Turn the checks on one module at a time."),
            step("demo-parts-5c", "fetch_url", #"{"url":"https://swift.example.net/main-actor"}"#, "Use MainActor for UI state."),
            step("demo-parts-5d", "calculator", #"{"expression":"2*2"}"#, "4"),
        ]
        answer.toolSteps = [
            step("demo-parts-1", "web_search_exa", #"{"query":"swift actor await"}"#, demoSourcesResult),
            step("demo-parts-2", "fetch_url", #"{"url":"https://docs.example.com/swift/concurrency"}"#, "An actor protects its mutable state."),
            step("demo-parts-3", "fetch_url", #"{"url":"https://notes.example.com/sendable"}"#, "Isolation keeps data races out."),
            step("demo-parts-4", "calculator", #"{"expression":"1+1"}"#, "2"),
            subagent,
        ]
    }

    static let sourcesThreadTitle = "Swift actors with sources"

    @MainActor
    private static func insertSourcesThread(in context: ModelContext, at now: Date) {
        let thread = ThreadRecord(title: sourcesThreadTitle, createdAt: now.addingTimeInterval(120),
                                  modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let question = MessageRecord(role: .user, content: "Explain Swift actors in a few lines, with a small example.",
                                     createdAt: thread.createdAt)
        let answer = MessageRecord(role: .assistant, content: markdownAnswer, createdAt: thread.createdAt.addingTimeInterval(20),
                                   modelName: "Claude Sonnet 4.6", modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        answer.metadata = ResponseMetadata(
            requestID: "req_sources", servedModelID: "anthropic/claude-sonnet-4-6", servedModelName: "Claude Sonnet 4.6",
            provider: "Anthropic", costUSD: Decimal(string: "0.0123"), promptTokens: 1210, completionTokens: 188,
            upstreamLatencyMs: 900, ttftMs: 900, totalMs: 4800)
        context.insert(question)
        context.insert(answer)
        question.thread = thread
        answer.thread = thread
        let call = ToolCall(id: "demo-sources", name: "web_search_exa", argumentsJSON: #"{"query":"swift actors"}"#)
        answer.toolSteps = [ToolStep(
            call: call, result: ToolResult(callID: call.id, name: call.name, text: demoSourcesResult, isError: false))]
    }

    /// The text a search tool returns, the way `WebGrounding.parse` reads it. Reserved example hosts, so nothing is real.
    private static let demoSourcesResult = """
    Title: Concurrency, the actor model
    URL: https://docs.example.com/swift/concurrency
    Highlights:
    An actor protects its mutable state.

    Title: Actors in practice
    URL: https://www.example.org/articles/actors
    Highlights:
    Calls from outside need await.

    Title: Actors in practice (print view)
    URL: https://example.org/articles/actors/
    Highlights:
    The same article, written another way.

    Title: Main actor and UI state
    URL: https://swift.example.net/main-actor
    Highlights:
    Use MainActor for UI state.

    Title: Sendable and isolation
    URL: https://notes.example.com/sendable
    Highlights:
    Isolation keeps data races out.

    Title: Migrating to strict concurrency
    URL: https://blog.example.net/strict-concurrency
    Highlights:
    Turn the checks on one module at a time.
    """

    @MainActor
    private static func insertToolThread(in context: ModelContext, at now: Date) {
        let thread = ThreadRecord(title: "Latest Swift news", createdAt: now.addingTimeInterval(60),
                                  modelID: "anyrouter/anthropic/claude-sonnet-4-6")
        context.insert(thread)
        let question = MessageRecord(role: .user, content: "What is new in Swift 7?", createdAt: thread.createdAt)
        let answer = MessageRecord(role: .assistant, content: "Swift 7 brings typed throws and quicker builds.",
                                   createdAt: thread.createdAt.addingTimeInterval(20))
        context.insert(question)
        context.insert(answer)
        question.thread = thread
        answer.thread = thread
        let call = ToolCall(id: "demo-search", name: "web_search", argumentsJSON: #"{"query":"what is new in Swift 7"}"#)
        answer.toolSteps = [ToolStep(
            call: call,
            result: ToolResult(callID: call.id, name: call.name, text: demoSearchResult, isError: false))]
    }

    @MainActor
    static func install(registry: ModelRegistry) -> (settings: AppSettings, models: ModelStore, hub: any ModelHubService, account: any AccountService) {
        let suite = "oneni.anyr.app.demo"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        if !UserDefaults.standard.bool(forKey: "ARDemoKeepSettings") { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.cloudSharingAccepted = !UserDefaults.standard.bool(forKey: "ARDemoAskCloudConsent")
        settings.appleCloudAccepted = settings.cloudSharingAccepted && !demoPCC.isEmpty
        if UserDefaults.standard.object(forKey: "ARReplyTextStep") != nil {
            settings.replyTextStep = UserDefaults.standard.integer(forKey: "ARReplyTextStep")
        }
        if let raw = UserDefaults.standard.string(forKey: "ARReplyFont"), let font = ReplyFont(rawValue: raw) {
            settings.replyFont = font
        }
        // `-ARDemoAwaySeconds 120`: the app went to the background that long ago, so a launch is a return after time away.
        if UserDefaults.standard.object(forKey: "ARDemoAwaySeconds") != nil {
            settings.lastBackgroundedAt = .now.addingTimeInterval(-Double(UserDefaults.standard.integer(forKey: "ARDemoAwaySeconds")))
        }
        if let raw = UserDefaults.standard.string(forKey: "ARAppearance"),
           let appearance = AppSettings.Appearance(rawValue: raw) {
            settings.appearance = appearance
        }
        // Signed out the catalog is still public, but nothing in it can be used yet.
        let cloud = onboarding ? [] : signedOut
            ? (cloudModels + [keyCloudModel]).map { var model = $0; model.isInstalled = false; return model }
            : cloudModels + [keyCloudModel] + extraCloudModels
        registry.register(DemoEngine(source: .apple, models: [descriptor("apple/foundation", .apple, "Apple Intelligence", installed: !onboarding)] + demoPCC))
        registry.register(DemoEngine(source: .gguf, models: onboarding ? [] : installedLocal))
        let cloudEngine = DemoEngine(source: .anyrouter, models: cloud, listDelay: .seconds(cloudDelay))
        if approval {
            registry.register(DemoApprovalEngine(base: cloudEngine))
        } else if appControl {
            registry.register(DemoAppControlEngine(base: cloudEngine))
        } else {
            registry.register(cloudEngine)
        }
        let account: any AccountService = DemoAccount(state: signedOut || onboarding ? .signedOut : .signedIn)
        return (settings, ModelStore(registry: registry, defaults: defaults), DemoHub(installed: !onboarding), account)
    }

    fileprivate static func descriptor(_ id: String, _ source: ModelSource, _ name: String,
                                       size: Int64? = nil, installed: Bool = true) -> ModelDescriptor {
        // A local model's family logo key, as the catalog gives one: its family's first word ("Llama 3.1 8B" is "llama").
        let logo = source == .gguf || source == .mlx ? name.split(separator: " ").first.map { $0.lowercased() } : nil
        return ModelDescriptor(id: id, source: source, displayName: name, contextLength: 8192,
                               capabilities: [.chat], sizeBytes: size, isInstalled: installed, familyLogo: logo)
    }

    private static func cloudDescriptor(
        _ id: String, _ name: String, input: Decimal, output: Decimal, context: Int, upstreams: Int,
        members: Int? = nil, vision: Bool = false, reasoning: Bool = false
    ) -> ModelDescriptor {
        var model = descriptor("anyrouter/\(id)", .anyrouter, name)
        // Real AnyRouter models take tool calls, so the @ list offers plugins like Exa in demo data too.
        model.capabilities.insert(.tools)
        model.contextLength = context
        model.cloud = CloudInfo(
            pricing: CloudPricing(
                input: input, output: output, cacheRead: nil,
                billing: input == 0 && output == 0 ? .free : .credits),
            availability: .usable, upstreamCount: upstreams, memberCount: members,
            supportsVision: vision, supportsReasoning: reasoning, created: nil, logoURL: nil)
        return model
    }

    private static var keyCloudModel: ModelDescriptor {
        var model = cloudDescriptor("x-ai/grok-4", "Grok 4", input: 3, output: 15, context: 256_000, upstreams: 3)
        model.cloud?.availability = .needsKey
        model.isInstalled = false
        return model
    }

    private static var extraCloudModels: [ModelDescriptor] {
        (0..<max(extraModels, 0)).map {
            let number = String(format: "%03d", $0 + 1)
            return descriptor("anyrouter/bench/model-\(number)", .anyrouter, "Bench model \(number)")
        }
    }

    @MainActor
    private static func insertLongThread(into context: ModelContext, now: Date) {
        let thread = ThreadRecord(id: longThreadID, title: "Long thread", createdAt: now.addingTimeInterval(60),
                                  modelID: "apple/foundation")
        context.insert(thread)
        for index in 0..<longThreadMessages {
            let role: ModelMessage.Role = index.isMultiple(of: 2) ? .user : .assistant
            let text = role == .user ? "Question \(index / 2 + 1): how does this part work?" : longAnswer(number: index / 2 + 1)
            // In the past, so a message sent now comes after them; the thread itself stays newest in the sidebar.
            let record = MessageRecord(role: role, content: text, createdAt: now.addingTimeInterval(Double(index - longThreadMessages)))
            context.insert(record)
            record.thread = thread
        }
    }

    private static func longAnswer(number: Int) -> String {
        """
        Answer \(number). The short version: **keep state in one place** and let views read it.

        - First point about the design, with `inline code` in it.
        - Second point, a little longer so the line wraps on a phone screen and the layout has some work to do.

        ```swift
        let value = compute(\(number))
        print(value)
        ```

        That is all there is to it.
        """
    }

    private static let cloudModels: [ModelDescriptor] = [
        cloudDescriptor("anyrouter/auto", "AnyRouter Auto", input: 0, output: 0, context: 4_194_304,
                        upstreams: 1, members: 7, vision: true),
        cloudDescriptor("anyrouter/free", "AnyRouter Free", input: 0, output: 0, context: 1_048_576,
                        upstreams: 1, members: 5),
        cloudDescriptor("anthropic/claude-sonnet-4-6", "Claude Sonnet 4.6", input: 3, output: 15, context: 1_000_000,
                        upstreams: 35, vision: true, reasoning: true),
        cloudDescriptor("anthropic/claude-opus-4-5", "Claude Opus 4.5", input: 5, output: 25, context: 200_000,
                        upstreams: 28, vision: true, reasoning: true),
        cloudDescriptor("openai/gpt-5", "GPT-5", input: Decimal(string: "1.25")!, output: 10, context: 400_000,
                        upstreams: 26, vision: true, reasoning: true),
        cloudDescriptor("openai/gpt-5-mini", "GPT-5 mini", input: Decimal(string: "0.25")!, output: 2, context: 400_000,
                        upstreams: 22, vision: true),
        cloudDescriptor("google/gemini-2.5-pro", "Gemini 2.5 Pro", input: Decimal(string: "1.25")!, output: 10,
                        context: 1_048_576, upstreams: 18, vision: true, reasoning: true),
        cloudDescriptor("meta-llama/llama-4-maverick", "Llama 4 Maverick", input: Decimal(string: "0.15")!,
                        output: Decimal(string: "0.6")!, context: 1_000_000, upstreams: 9),
    ]

    static var lowPriceModelID: String { cloudModels[cloudModels.count - 1].id }

    private static let localCatalog: [(id: String, name: String, size: Int64, summary: String, tags: [String], fit: ModelFit, family: String)] = [
        ("gguf/unsloth/Qwen3.5-0.8B-GGUF/Qwen3.5-0.8B-Q4_K_M.gguf", "Qwen 3.5 0.8B", 532_517_120,
         "Small and fast. Good for quick answers.", ["gguf", "0.8B", "Q4_K_M"], .fits, "qwen35"),
        ("gguf/bartowski/Llama-3.2-1B-Instruct-GGUF/Llama-3.2-1B-Instruct-Q4_K_M.gguf", "Llama 3.2 1B Instruct", 808_000_000,
         "Meta's compact instruction model.", ["gguf", "1B", "Q4_K_M"], .fits, "llama32"),
        ("gguf/ggml-org/gemma-3-1b-it-GGUF/gemma-3-1b-it-Q4_K_M.gguf", "Gemma 3 1B", 806_000_000,
         "Google's small multilingual model.", ["gguf", "1B", "Q4_K_M"], .fits, "gemma3"),
        ("gguf/Qwen/Qwen3-1.7B-GGUF/Qwen3-1.7B-Q4_K_M.gguf", "Qwen3 1.7B", 1_280_000_000,
         "Stronger reasoning, still phone sized.", ["gguf", "1.7B", "Q4_K_M"], .fits, "qwen3"),
        ("gguf/bartowski/Llama-3.2-3B-Instruct-GGUF/Llama-3.2-3B-Instruct-Q4_K_M.gguf", "Llama 3.2 3B Instruct", 2_020_000_000,
         "Best quality of the small Llama models.", ["gguf", "3B", "Q4_K_M"], .tight, "llama32"),
        // The experimental 1-bit mixture-of-experts entry, under a demo repo id (the real one lives in catalog/models.json).
        ("gguf/demo/Inkling-2-Mini-GGUF/Inkling-2-Mini-1bit.gguf", "Inkling 2 Mini", 6_881_463_904,
         "Experimental 1-bit mixture of experts. Streams from storage; best with 16 GB.", ["gguf", "26B", "1-bit"], .tight, "inkling"),
    ]

    private static let familyNames = ["qwen35": "Qwen 3.5", "qwen3": "Qwen3", "llama32": "Llama 3.2", "gemma3": "Gemma 3", "inkling": "Inkling 2 Mini"]

    /// Sizes the demo estimate calls too big (3.2 GB for models): listed like any other, with "May not load on this iPhone".
    private static let tooBigCatalog: [(id: String, name: String, size: Int64, summary: String)] = [
        ("gguf/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf", "Llama 3.1 8B Instruct", 4_920_000_000,
         "A larger Llama for devices with more memory."),
        ("gguf/Qwen/Qwen3-14B-GGUF/Qwen3-14B-Q4_K_M.gguf", "Qwen3 14B", 9_000_000_000,
         "Strong reasoning, needs a lot of memory."),
    ]

    /// `-ARDemoPCC available` (or `notEntitled`): the picker's Cloud scope also has Apple Intelligence on Private Cloud
    /// Compute, ready with a 32K context or under Not available with the entitlement reason, for screenshots.
    private static var demoPCC: [ModelDescriptor] {
        switch UserDefaults.standard.string(forKey: "ARDemoPCC") {
        case "available": [ApplePCCLogic.descriptor(.available(contextSize: 32_768))]
        case "notEntitled": [ApplePCCLogic.descriptor(.notEntitled)]
        default: []
        }
    }

    /// `-ARDemoTooBigInstalled YES`: Llama 3.1 8B, which the demo estimate calls too big, is on the device too, so the
    /// picker and On-Device Models show an installed model the estimate doubts (still pickable, with a quiet line).
    static var hasTooBigInstalled: Bool { UserDefaults.standard.bool(forKey: "ARDemoTooBigInstalled") }

    private static var installedLocal: [ModelDescriptor] {
        let tooBig = hasTooBigInstalled ? tooBigCatalog.prefix(1).map { descriptor($0.id, .gguf, $0.name, size: $0.size) } : []
        return localCatalog.prefix(2).map { descriptor($0.id, .gguf, $0.name, size: $0.size) } + tooBig
    }

    fileprivate static var hubEntries: [LocalModelEntry] {
        let fitting = localCatalog.map {
            LocalModelEntry(descriptor: descriptor($0.id, .gguf, $0.name, size: $0.size, installed: false),
                            summary: $0.summary, tags: $0.tags, fit: $0.fit, isUserAdded: false,
                            familyID: $0.family, familyName: familyNames[$0.family])
        }
        let tooBig = tooBigCatalog.map { model in
            let detail = FitDetail(
                verdict: .wontFit, neededBytes: model.size + 1_200_000_000, budgetBytes: 3_200_000_000, context: 512,
                maxReply: 64, streamsFromStorage: false, isEstimate: false)
            return LocalModelEntry(
                descriptor: descriptor(model.id, .gguf, model.name, size: model.size, installed: false),
                summary: model.summary, tags: ["gguf", "Q4_K_M"], fit: .wontFit, isUserAdded: false, fitDetail: detail)
        }
        return fitting + tooBig
    }

    private static let markdownAnswer = """
    An **actor** protects its own mutable state: only one task runs inside it at a time, so you avoid data races without locks.

    Key points:

    - Access from outside needs `await`, because the call may wait its turn.
    - State is isolated by default; `nonisolated` opts a member out.
    - Use `@MainActor` for UI state.

    ```swift
    actor Counter {
        private var value = 0

        func increment() -> Int {
            value += 1
            return value
        }
    }

    let counter = Counter()
    let next = await counter.increment()
    ```

    Calls from several tasks are queued, so `value` is always updated safely.
    """
}

struct DemoCatalogSource: ModelCatalogSource {
    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] {
        [.decision: [
            Self.model("anyrouter/decision", "AnyRouter Decision", vision: false, input: 0, output: 0),
            Self.model("google/gemini-decision-1", "Gemini Decision 1", vision: true, input: Decimal(string: "0.3")!, output: 1),
        ]]
    }

    private static func model(_ id: String, _ name: String, vision: Bool, input: Decimal, output: Decimal) -> ModelDescriptor {
        ModelDescriptor(
            id: "anyrouter/\(id)", source: .anyrouter, displayName: name, contextLength: 131_072,
            capabilities: vision ? ModelCapabilities(["decision", "vision"]) : ModelCapabilities(["decision"]), sizeBytes: nil, isInstalled: true,
            cloud: CloudInfo(
                pricing: CloudPricing(input: input, output: output, cacheRead: nil, billing: input == 0 ? .free : .credits),
                availability: .usable, upstreamCount: 1, memberCount: nil, supportsVision: vision, supportsReasoning: false,
                created: nil, logoURL: nil))
    }
}

struct DemoDecisionsService: DecisionsService {
    func run(_ request: DecisionRequest) async throws -> DecisionResult {
        DecisionResult(
            model: request.model,
            answers: request.questions.map {
                DecisionAnswer(id: $0.id, prompt: $0.prompt, outcome: .answered(Self.verdict(for: $0.kind)), citations: [])
            },
            inputTokens: 120, outputTokens: 12, cost: 0, refusal: nil, latency: 0.8)
    }

    private static func verdict(for kind: DecisionQuestion.Kind) -> DecisionAnswer.Verdict {
        switch kind {
        case .yesNo:
            return .init(headline: "Yes", probability: 0.91, options: [.init(label: "Yes", probability: 0.91), .init(label: "No", probability: 0.09)])
        case .choice(let options):
            let shares = [0.68, 0.2, 0.08, 0.04]
            let ranked = options.enumerated().map { DecisionAnswer.Option(label: $1, probability: $0 < shares.count ? shares[$0] : 0.01) }
            return .init(headline: options[0], probability: ranked[0].probability, confidence: 0.8, options: ranked)
        case .rubric(let levels):
            let top = levels.count - 1
            let level = min(top, levels.count * 3 / 4)
            let near = [(level, 0.6), (level - 1, 0.25), (level + 1, 0.15)].filter { (0...top).contains($0.0) }
            return .init(
                headline: String(level), probability: nil, score: Double(level), maxScore: Double(top), note: levels[level],
                confidence: 0.7, options: near.map { .init(label: levels[$0.0], probability: $0.1) })
        }
    }
}

struct DemoEngine: ModelProvider {
    let source: ModelSource
    let models: [ModelDescriptor]
    var listDelay: Duration = .zero

    func availableModels() async throws -> [ModelDescriptor] {
        if listDelay > .zero { try await Task.sleep(for: listDelay) }
        return models
    }

    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] {
        var kinds = source == .anyrouter ? try await DemoCatalogSource().modelsByKind() : [:]
        kinds[.chat] = try await availableModels()
        return kinds
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        DemoModel(descriptor: descriptor)
    }
}

struct DemoModel: ChatModel {
    let descriptor: ModelDescriptor

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { continuation in
            if let error = DemoData.replyError {
                continuation.finish(throwing: error)
                return
            }
            let channelPlan = Self.plan(for: request)
            guard channelPlan == nil, let plan = DemoData.stream else {
                continuation.yield(.text(channelPlan ?? "This is a demo reply."))
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
                return
            }
            let task = Task {
                let interval = Duration.seconds(1) / plan.perSecond
                for index in 0..<plan.tokens {
                    if Task.isCancelled { break }
                    continuation.yield(.text(Self.token(index)))
                    try? await Task.sleep(for: interval)
                }
                continuation.yield(.finish(reason: "stop"))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct DemoApprovalEngine: ModelProvider {
    let base: DemoEngine

    var source: ModelSource { base.source }

    func availableModels() async throws -> [ModelDescriptor] { try await base.availableModels() }

    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] { try await base.modelsByKind() }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        DemoApprovalModel(base: DemoModel(descriptor: descriptor))
    }
}

struct DemoApprovalModel: ChatModel {
    let base: DemoModel

    var descriptor: ModelDescriptor { base.descriptor }

    var traits: ModelTraits { ModelTraits(maxToolRounds: 2) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        guard request.tools.contains(where: { $0.name == DemoSendNoteTool.toolName }) else { return base.stream(request) }
        // The question is the last message until the run's first round comes back after it.
        let parts: [ModelPart]
        if let round = request.prompt.messages.last?.toolRounds?.last {
            parts = [.text("Result: " + (round.results.last?.text ?? "none")), .finish(reason: "stop")]
        } else {
            parts = [.toolCall(ToolCall(id: "demo-note", name: DemoSendNoteTool.toolName, argumentsJSON: "{}")), .finish(reason: "tool_calls")]
        }
        return AsyncThrowingStream { continuation in
            for part in parts { continuation.yield(part) }
            continuation.finish()
        }
    }
}

struct DemoAppControlEngine: ModelProvider {
    let base: DemoEngine

    var source: ModelSource { base.source }

    func availableModels() async throws -> [ModelDescriptor] { try await base.availableModels() }

    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] { try await base.modelsByKind() }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        DemoAppControlModel(base: DemoModel(descriptor: descriptor))
    }
}

struct DemoAppControlModel: ChatModel {
    let base: DemoModel

    var descriptor: ModelDescriptor { base.descriptor }

    var traits: ModelTraits { ModelTraits(maxToolRounds: 2) }

    private static func arguments(for question: String) -> String? {
        let words = question.lowercased()
        if words.contains("text") { return #"{"key":"text_size","value":"large"}"# }
        if words.contains("model") { return #"{"key":"chat_model","value":"\#(DemoData.lowPriceModelID)"}"# }
        return words.contains("sign out") ? #"{"key":"account","value":"open"}"# : nil
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        guard request.tools.contains(where: { $0.name == AppControlTool.change }), let last = request.prompt.messages.last else {
            return base.stream(request)
        }
        let parts: [ModelPart]
        if last.toolRounds?.last != nil {
            parts = [.text("That is all."), .finish(reason: "stop")]
        } else if let arguments = Self.arguments(for: last.content) {
            parts = [.toolCall(ToolCall(id: UUID().uuidString, name: AppControlTool.change, argumentsJSON: arguments)), .finish(reason: "tool_calls")]
        } else {
            return base.stream(request)
        }
        return AsyncThrowingStream { continuation in
            for part in parts { continuation.yield(part) }
            continuation.finish()
        }
    }
}

struct DemoSendNoteTool: BuiltInTool {
    static let toolName = "send_note"
    let name = DemoSendNoteTool.toolName
    let title = "Send note"
    let summary = "Sends a note."
    let description = "Sends a note."
    let schema: JSONSchema = #"{"type":"object"}"#
    let sideEffect = ToolSideEffect.external

    func run(_ arguments: JSONValue) async throws -> String { "The note was sent." }
}

extension DemoModel {
    static func token(_ index: Int) -> String {
        let block = index % 120
        switch block {
        case 0: return "\n\n- "
        case 1..<20: return "word\(index) "
        case 20: return "\n- "
        case 21..<40: return "item\(index) "
        case 40: return "\n\n**"
        case 41: return "Note"
        case 42: return "** "
        case 43..<70: return "text\(index) "
        case 70: return "\n\n```swift\n"
        case 71..<80: return "let v\(index) = \(index)\n"
        case 80: return "```\n\n"
        default: return "plain\(index) "
        }
    }
}

@MainActor @Observable
final class DemoAccount: AccountService {
    private(set) var state: AccountState

    init(state: AccountState) { self.state = state }

    var summary: AccountSummary? {
        guard state.isSignedIn else { return nil }
        return AccountSummary.parse(
            me: Data(#"{"data":{"name":"Ada Lovelace","email":"you@example.com","plan":"pro"}}"#.utf8),
            credits: Data(#"{"balance":12.5,"used":3.25,"free_requests":{"remaining":4,"limit":5}}"#.utf8),
            key: nil)
    }

    func signIn(mode: AuthMode) async throws { state = .signedIn }
    func signOut() async { state = .signedOut }
    func refreshSummary() async {}
}

/// `-ARDemoOffCatalog YES` adds, on disk only, a model the catalog dropped (Qwen3 0.6B) and an unfinished download, so
/// On-Device Models and Storage show both and the UI test can delete them.
@MainActor @Observable
final class DemoHub: ModelHubService {
    private(set) var catalog: [LocalModelEntry]
    var lastError: String?
    var remoteCatalogURL = ""
    var usesDevelopmentCatalog = false
    var memoryLimitNote: String?
    private(set) var storageItems: [StorageInventoryLogic.Item] = []
    private(set) var offCatalogModels: [LocalModelEntry] = []
    private let states: [String: DownloadState]
    private var folders: [ModelFolder] = []
    private var running: Set<String> = []

    init(installed: Bool) {
        let entries = DemoData.hubEntries
        catalog = entries
        var states: [String: DownloadState] = [:]
        // Built in locals: an @Observable class cannot set its properties before every one has a value.
        var folders: [ModelFolder] = []
        var running: Set<String> = []
        if installed {
            states[entries[0].id] = .installed
            states[entries[1].id] = .installed
            // `-ARDemoNoDownload YES` (App Store screenshots): no download in progress, so no download bar on every screen.
            let downloading = !UserDefaults.standard.bool(forKey: "ARDemoNoDownload")
            if downloading { states[entries[2].id] = .downloading(progress: 0.42) }
            if DemoData.hasTooBigInstalled, let tooBig = entries.first(where: { $0.fit == .wontFit }) { states[tooBig.id] = .installed }
            folders = entries.prefix(2).map { DemoHub.installedFolder(id: $0.id, repo: $0.repo, bytes: $0.descriptor.sizeBytes ?? 0) }
            let moving = CatalogEntry(repo: "ggml-org/gemma-3-1b-it-GGUF", format: .gguf, file: "gemma-3-1b-it-Q4_K_M.gguf",
                                      title: entries[2].descriptor.displayName)
            if downloading {
                folders.append(ModelFolder(name: "demo-downloading", hasJob: true, job: DownloadJobRecord(entry: moving, files: []),
                                           bytes: 338_000_000))
                running = ["demo-downloading"]
            }
            if UserDefaults.standard.bool(forKey: "ARDemoOffCatalog") {
                folders.append(DemoHub.installedFolder(
                    id: "gguf/unsloth/Qwen3-0.6B-GGUF/Qwen3-0.6B-Q4_K_M.gguf", repo: "unsloth/Qwen3-0.6B-GGUF", bytes: 396_705_472))
                let stopped = CatalogEntry(repo: "unsloth/gemma-3-4b-it-GGUF", format: .gguf, file: "gemma-3-4b-it-Q4_K_M.gguf",
                                           title: "Gemma 3 4B")
                folders.append(ModelFolder(name: "demo-unfinished", hasJob: true, job: DownloadJobRecord(entry: stopped, files: []),
                                           bytes: 412_000_000))
            }
        }
        self.states = states
        self.folders = folders
        self.running = running
        rescan()
    }

    private static func installedFolder(id: String, repo: String, bytes: Int64) -> ModelFolder {
        let manifest = InstalledManifest(entryID: id, repo: repo, format: .gguf, revision: nil,
                                         files: [.init(path: "model.gguf", size: bytes)], completedAt: .distantPast)
        return ModelFolder(name: LocalModelStorage.directoryName(forEntryID: id), hasManifest: true, manifest: manifest, bytes: bytes)
    }

    private func rescan() {
        let names = Dictionary(catalog.map { ($0.id, $0.descriptor.displayName) }, uniquingKeysWith: { first, _ in first })
        storageItems = StorageInventoryLogic.items(folders: folders, names: names, running: running)
        offCatalogModels = StorageInventoryLogic.offCatalogEntries(storageItems)
    }

    /// Off-catalog rows and leftovers go from the list; catalog models stay, like Delete on them in the demo.
    func deleteStorageItem(_ item: StorageInventoryLogic.Item) async {
        guard !item.isRunning, item.kind != .installed else { return }
        folders.removeAll { item.folders.contains($0.name) }
        rescan()
    }

    func reload() async {}
    func refreshCatalog() async {}
    func setUsesDevelopmentCatalog(_ on: Bool) async { usesDevelopmentCatalog = on }
    func downloadState(for modelID: String) -> DownloadState {
        states[modelID] ?? (offCatalogModels.contains { $0.id == modelID } ? .installed : .notInstalled)
    }
    func download(_ entry: LocalModelEntry) {}
    func pause(modelID: String) {}
    func resume(modelID: String) {}
    func cancel(modelID: String) {}
    func delete(modelID: String) async {
        if let item = storageItems.first(where: { $0.id == modelID && $0.kind == .offCatalog }) { await deleteStorageItem(item) }
    }
    func searchRepos(_ query: String) async throws -> [RepoHit] { [] }
    func entries(for hit: RepoHit) async throws -> [LocalModelEntry] { [] }
    func addRepo(_ hit: RepoHit) async throws {}
    func removeUserModel(modelID: String) async {}
    func setRemoteCatalogURL(_ text: String) async throws {}
}

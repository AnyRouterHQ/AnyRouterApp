import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// The files of a bot: no chat and no other bot may see them, whatever tool is used.
@MainActor
struct AgentFilesTests {
    private struct AllowsAll: ToolApproving {
        func decide(_ request: ToolApprovalRequest) async -> ToolDecision { .allowOnce }
    }

    private final class Asked: ToolApproving, @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String?] = []

        var botNames: [String?] { lock.withLock { names } }

        func decide(_ request: ToolApprovalRequest) async -> ToolDecision {
            lock.withLock { names.append(request.botName) }
            return .deny
        }
    }

    private func call(_ name: String, _ arguments: String, of botID: String?, in registry: ToolRegistry) async throws -> ToolResult {
        let host = try #require(registry.makeHost(approver: AllowsAll(), context: ToolContext(modelSource: .anyrouter, botID: botID)))
        return await host.execute(ToolCall(id: UUID().uuidString, name: name, argumentsJSON: arguments))
    }

    @Test func eachBotWorksInItsOwnFolderAndTheChatsKeepTheirs() async throws {
        let base = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let defaults = testDefaults()
        let integrations = IntegrationsStore(
            defaults: defaults, credentials: FakeCredentialStore(), anyRouterToken: { nil }, session: MCPStubProtocol.session())
        // Device access is not what is tested, and nothing would answer its question here.
        let registry = ToolRegistry(
            integrations: integrations, builtIns: ToolRegistry.standardBuiltIns() + [AgentFileFinder()], defaults: defaults,
            folders: WorkspaceFolders(base: { base }))
        // Written before bots had folders of their own, so nobody knows whose it is: it stays with the chats.
        let old = try WorkspaceFolders(base: { base }).chats().appending(path: "secret.txt")
        try Data("of the chats".utf8).write(to: old)
        #expect(try await call("workspace_write", #"{"path":"secret.txt","text":"of bot a"}"#, of: "a", in: registry).isError == false)
        #expect(try await call("workspace_read", #"{"path":"secret.txt"}"#, of: "a", in: registry).text == "of bot a")
        #expect(try await call("workspace_read", #"{"path":"secret.txt"}"#, of: nil, in: registry).text == "of the chats")

        #expect(try await call("workspace_list", "{}", of: "b", in: registry).text == "(empty)")
        #expect(try await call("workspace_list", "{}", of: nil, in: registry).text == "secret.txt")
        #expect(try await call("workspace_read", #"{"path":"secret.txt"}"#, of: "b", in: registry).isError)
        #expect(try await call("workspace_read", #"{"path":"../a/secret.txt"}"#, of: "b", in: registry).isError)
        #expect(try await call("workspace_read", #"{"path":"../BotFiles/a/secret.txt"}"#, of: nil, in: registry).isError)
        let program = #"{"code":"workspace.list('.') + workspace.read('secret.txt') + workspace.read('../a/secret.txt')"}"#
        #expect(try await call("workspace_eval", program, of: "b", in: registry).text.isEmpty)
        #expect(try await call("workspace_eval", program, of: "a", in: registry).text == "secret.txtof bot a")
        #expect(try await call("find_files", #"{"query":"secret"}"#, of: "b", in: registry).text.isEmpty)
        #expect(try await call("find_files", #"{"query":"secret"}"#, of: "a", in: registry).text == "of bot a")
    }

    @Test func anIdFromOutsideNeverLeavesTheFolderOfBots() throws {
        #expect(WorkspaceFolders.folderName(of: "0b9c-1") == "0b9c-1")
        let odd = ["..", "../Workspace", "A", "a/b", "", "a\n", String(repeating: "a", count: 64)]
        let names = odd.map(WorkspaceFolders.folderName)
        #expect(Set(names).count == odd.count)
        #expect(names.allSatisfy { $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
        #expect(!names.contains(odd[6]))
    }

    @Test func deletingABotDeletesItsFiles() async throws {
        let rig = try await AgentRig()
        let kept = try rig.makeAgent(), gone = try rig.makeAgent()
        let files = try [kept.id, gone.id].map { try WorkspaceFolders.shared.bot($0).appending(path: "a.txt") }
        defer { WorkspaceFolders.shared.deleteBot(kept.id) }
        for file in files { try Data("x".utf8).write(to: file) }
        try rig.store.delete(gone.id)
        #expect(files.map { FileManager.default.fileExists(atPath: $0.path) } == [true, false])
    }

    @Test func aChatSaysWhichBotAsksAndWhoseFilesItUses() async throws {
        let rig = try await AgentRig([.call("send_note", "{}")])
        let agent = try rig.makeAgent {
            $0.name = "Writer"
            $0.modelRef = "anyrouter/auto"
        }
        rig.store.isSignedIn = { true }
        let asked = Asked()
        let thread = try #require(rig.store.thread(try rig.store.openThread(for: agent.id)))
        try await say("Hello", in: thread, of: rig, approver: asked)
        #expect(asked.botNames == ["Writer"] && rig.toolContexts.last?.botID == agent.id)

        rig.script.add(.call("send_note", "{}"))
        let plain = ThreadRecord(title: "Plain", modelID: "anyrouter/auto")
        rig.context.insert(plain)
        try await say("Hello", in: plain, of: rig, approver: asked)
        #expect(asked.botNames == ["Writer", nil] && rig.toolContexts.last?.botID == nil)
    }

    private func say(_ text: String, in thread: ThreadRecord, of rig: AgentRig, approver: any ToolApproving) async throws {
        let chat = rig.chat(for: thread, approver: approver)
        chat.input = text
        chat.send()
        await chat.finishReplying()
    }
}

/// `find_files` without its question to iOS.
private struct AgentFileFinder: FolderTool {
    var root: @Sendable () throws -> URL = { throw BuiltInToolError("No folder was set.") }
    let name = "find_files"
    let title = "Find files"
    let summary = ""
    let description = "Finds files."
    let schema: JSONSchema = #"{"type":"object"}"#

    func run(_ arguments: JSONValue) async throws -> String {
        let folder = try root()
        return try FindFilesTool.scan(root: folder, words: [arguments["query"]?.string ?? ""]).matches
            .map { try String(contentsOf: folder.appending(path: $0.path), encoding: .utf8) }.joined()
    }
}

import Foundation
import Testing
@testable import AnyRouter

struct WorkspaceTests {
    @Test func aPathThatClimbsOutIsRefused() throws {
        let root = URL(fileURLWithPath: "/tmp/workspace-root", isDirectory: true)
        #expect(throws: BuiltInToolError.self) { try WorkspaceFiles.resolve("../secret", under: root) }
        #expect(throws: BuiltInToolError.self) { try WorkspaceFiles.resolve("/etc/passwd", under: root) }
        #expect(try WorkspaceFiles.resolve("notes/a.txt", under: root).path == "/tmp/workspace-root/notes/a.txt")
    }

    @Test func javascriptCanWriteAndReadOnlyInsideTheWorkspace() async throws {
        let root = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let tool = WorkspaceEvalTool(root: { root })
        let wrote = try await tool.run(.object(["code": .string("workspace.write('hello.txt', 'hi'); workspace.read('hello.txt')")]))
        #expect(wrote == "hi")
        let escaped = try await tool.run(.object(["code": .string("workspace.read('../secret')")]))
        #expect(escaped.isEmpty)
    }
}
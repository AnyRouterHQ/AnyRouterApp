import Foundation
import JavaScriptCore

/// A directory the app owns. Every workspace tool resolves paths against it and refuses anything that escapes.
enum WorkspaceFiles {
    static let maxBytes = 256_000

    static func root() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = base.appendingPathComponent("Workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `relative` is a path inside the workspace. `.` is the root. `..` and absolute paths are refused.
    static func resolve(_ relative: String, under root: URL) throws -> URL {
        let trimmed = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "." { return root.standardizedFileURL }
        if trimmed.hasPrefix("/") || trimmed.contains("..") {
            throw BuiltInToolError("That path is outside the workspace.")
        }
        let url = root.appendingPathComponent(trimmed).standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        guard url.path == rootPath || url.path.hasPrefix(rootPath + "/") else {
            throw BuiltInToolError("That path is outside the workspace.")
        }
        return url
    }
}

struct WorkspaceListTool: BuiltInTool {
    let name = "workspace_list"
    let title = "List workspace"
    let summary = "List files in the app workspace"
    let description = "List the files and folders in the app's workspace. Pass a relative path, or omit it for the top."
    let schema: JSONSchema = #"{"type":"object","properties":{"path":{"type":"string"}}}"#

    func run(_ arguments: JSONValue) async throws -> String {
        let root = try WorkspaceFiles.root()
        let url = try WorkspaceFiles.resolve(arguments["path"]?.string ?? ".", under: root)
        let names = try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
        return names.isEmpty ? "(empty)" : names.joined(separator: "\n")
    }
}

struct WorkspaceReadTool: BuiltInTool {
    let name = "workspace_read"
    let title = "Read workspace file"
    let summary = "Read a file in the app workspace"
    let description = "Read a text file in the app's workspace. The path is relative to that folder."
    let schema: JSONSchema = #"{"type":"object","properties":{"path":{"type":"string"}},"required":["path"]}"#

    func run(_ arguments: JSONValue) async throws -> String {
        guard let path = arguments["path"]?.string, !path.isEmpty else {
            throw BuiltInToolError("Missing the \"path\" argument.")
        }
        let url = try WorkspaceFiles.resolve(path, under: WorkspaceFiles.root())
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BuiltInToolError("No file at \(path).")
        }
        let data = try Data(contentsOf: url)
        guard data.count <= WorkspaceFiles.maxBytes else { throw BuiltInToolError("That file is too large.") }
        guard let text = String(data: data, encoding: .utf8) else { throw BuiltInToolError("That file is not text.") }
        return text
    }
}

struct WorkspaceWriteTool: BuiltInTool {
    let name = "workspace_write"
    let title = "Write workspace file"
    let summary = "Write a file in the app workspace"
    let description = "Write text to a file in the app's workspace. The path is relative. Parent folders are created."
    let sideEffect = ToolSideEffect.write
    let schema: JSONSchema = #"{"type":"object","properties":{"path":{"type":"string"},"text":{"type":"string"}},"required":["path","text"]}"#

    func run(_ arguments: JSONValue) async throws -> String {
        guard let path = arguments["path"]?.string, !path.isEmpty else {
            throw BuiltInToolError("Missing the \"path\" argument.")
        }
        guard let text = arguments["text"]?.string else { throw BuiltInToolError("Missing the \"text\" argument.") }
        guard text.utf8.count <= WorkspaceFiles.maxBytes else { throw BuiltInToolError("That text is too large.") }
        let url = try WorkspaceFiles.resolve(path, under: WorkspaceFiles.root())
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return "Wrote \(path)."
    }
}

/// JavaScript in the workspace. No network. The only files it can touch are the ones `workspace.read` and
/// `workspace.write` already confine.
struct WorkspaceEvalTool: BuiltInTool {
    let name = "workspace_eval"
    let title = "Run workspace code"
    let summary = "Run JavaScript in the workspace"
    let description = "Run a JavaScript program. It can call workspace.read(path), workspace.write(path, text) and workspace.list(path). It has no network."
    let sideEffect = ToolSideEffect.write
    let schema: JSONSchema = #"{"type":"object","properties":{"code":{"type":"string"}},"required":["code"]}"#

    func run(_ arguments: JSONValue) async throws -> String {
        guard let code = arguments["code"]?.string, !code.isEmpty else {
            throw BuiltInToolError("Missing the \"code\" argument.")
        }
        guard code.count <= 8_000 else { throw BuiltInToolError("That program is too long.") }
        let root = try WorkspaceFiles.root()
        return try Self.evaluate(code, root: root)
    }

    private static func evaluate(_ code: String, root: URL) throws -> String {
        guard let context = JSContext() else { throw BuiltInToolError("JavaScript is not available.") }
        final class Box: @unchecked Sendable { var message: String? }
        let box = Box()
        context.exceptionHandler = { _, value in box.message = value?.toString() }
        let workspace = JSValue(newObjectIn: context)
        let list: @convention(block) (String) -> String = { path in
            guard let url = try? WorkspaceFiles.resolve(path, under: root),
                  let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return "" }
            return names.sorted().joined(separator: "\n")
        }
        let readFile: @convention(block) (String) -> String = { path in
            guard let url = try? WorkspaceFiles.resolve(path, under: root),
                  let data = try? Data(contentsOf: url), data.count <= WorkspaceFiles.maxBytes,
                  let text = String(data: data, encoding: .utf8) else { return "" }
            return text
        }
        let writeFile: @convention(block) (String, String) -> String = { path, text in
            guard text.utf8.count <= WorkspaceFiles.maxBytes,
                  let url = try? WorkspaceFiles.resolve(path, under: root) else { return "refused" }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try Data(text.utf8).write(to: url)
                return "ok"
            } catch { return "refused" }
        }
        workspace?.setObject(list, forKeyedSubscript: "list" as NSString)
        workspace?.setObject(readFile, forKeyedSubscript: "read" as NSString)
        workspace?.setObject(writeFile, forKeyedSubscript: "write" as NSString)
        context.setObject(workspace, forKeyedSubscript: "workspace" as NSString)
        let value = context.evaluateScript(code)
        if let message = box.message { throw BuiltInToolError(message) }
        let text = value?.toString() ?? ""
        return text.count <= 6_000 ? text : String(text.prefix(6_000))
    }
}

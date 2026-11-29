import Foundation

/// The `create_artifact` and `update_artifact` tools: their words for the model and how their arguments read. The rules
/// follow the public artifacts guide (https://anyrouter.dev/artifacts.md), so a saved artifact can be published as it is.
enum ArtifactToolLogic {
    static let createName = "create_artifact"
    static let updateName = "update_artifact"
    /// "title: up to 120 characters" (POST /api/v1/artifacts).
    static let maxTitle = 120

    static let createDescription = """
        Make an artifact: a page, document, diagram or code file that the user opens full screen in the app. files maps \
        each path to its text. entry_path is the file shown: .html, .md, .svg, .jsx, .tsx, .mmd, .sheet.json, \
        .whiteboard.json or a source file such as .py. A page loads its own .js, .css and .json files by relative path, and \
        nothing from the web. It stays on this device until the user publishes it.
        """
    static let updateDescription = """
        Change an artifact made earlier in this chat. files: each path gets its new text, null removes it, other files \
        stay. title and entry_path are optional.
        """
    static let createSchema = ##"{"type":"object","properties":{"title":{"type":"string","description":"Up to 120 characters."},"entry_path":{"type":"string","description":"The file shown, one of the files."},"files":{"type":"object","additionalProperties":{"type":"string"},"description":"Path to the file's text."}},"required":["title","entry_path","files"]}"##
    static let updateSchema = ##"{"type":"object","properties":{"artifact_id":{"type":"string"},"title":{"type":"string"},"entry_path":{"type":"string"},"files":{"type":"object","additionalProperties":{"type":["string","null"]},"description":"Path to the new text, or null to remove the file."}},"required":["artifact_id"]}"##

    struct Draft: Equatable {
        var title: String
        var entryPath: String
        var files: [String: String]
    }

    /// An update: `files` maps a path to its new text, or to nil to remove it; paths not named stay.
    struct Change: Equatable {
        var id: UUID
        var title: String?
        var entryPath: String?
        var files: [String: String?]
    }

    static func draft(from arguments: JSONValue) throws -> Draft {
        let title = try cleanTitle(arguments["title"]?.string)
        guard let entry = arguments["entry_path"]?.string else { throw BuiltInToolError("Missing \"entry_path\".") }
        guard let object = arguments["files"]?.object, !object.isEmpty else {
            throw BuiltInToolError("Missing the \"files\" object: each path to its text.")
        }
        var files: [String: String] = [:]
        for (path, value) in object {
            guard let text = value.string else { throw BuiltInToolError("The file \(path) needs text.") }
            files[path] = text
        }
        if let problem = ArtifactPaths.problem(paths: Array(files.keys), entry: entry) { throw BuiltInToolError(problem) }
        return Draft(title: title, entryPath: entry, files: files)
    }

    static func change(from arguments: JSONValue) throws -> Change {
        guard let raw = arguments["artifact_id"]?.string, let id = UUID(uuidString: raw.trimmingCharacters(in: .whitespaces)) else {
            throw BuiltInToolError("Missing \"artifact_id\": the id create_artifact gave.")
        }
        var files: [String: String?] = [:]
        for (path, value) in arguments["files"]?.object ?? [:] {
            switch value {
            case .null: files.updateValue(nil, forKey: path)
            case .string(let text): files.updateValue(text, forKey: path)
            default: throw BuiltInToolError("The file \(path) needs text, or null to remove it.")
            }
        }
        let title = try arguments["title"].map { try cleanTitle($0.string) }
        let entry = arguments["entry_path"]?.string
        guard !files.isEmpty || title != nil || entry != nil else { throw BuiltInToolError("Send files, title or entry_path to change.") }
        return Change(id: id, title: title, entryPath: entry, files: files)
    }

    /// Trimmed and cut to `maxTitle`; a missing or blank title is refused.
    static func cleanTitle(_ raw: String?) throws -> String {
        let title = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { throw BuiltInToolError("Give the artifact a title.") }
        return String(title.prefix(maxTitle))
    }

    /// The file paths after an update, sorted: a path with text is added or kept, a path with nil is removed.
    static func paths(_ current: [String], applying files: [String: String?]) -> [String] {
        var paths = Set(current)
        for (path, text) in files {
            if text == nil { paths.remove(path) } else { paths.insert(path) }
        }
        return paths.sorted()
    }

    /// Every successful call's answer starts with this and the artifact's id, which `update_artifact` takes and the reply's
    /// card reads (`ArtifactCardLogic`).
    static let resultPrefix = "Artifact "

    /// What the model reads after a call.
    static func reply(id: UUID, title: String, kind: ArtifactKind, files: Int, revision: Int) -> String {
        let what = revision == 1 ? "made" : "updated to revision \(revision)"
        return "\(resultPrefix)\(id.uuidString) \(what): “\(title)”, \(kind.rawValue), \(files) \(files == 1 ? "file" : "files"). "
            + "The user opens it from a card in your reply. It stays on this device until they publish it."
    }
}

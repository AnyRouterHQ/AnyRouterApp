import Foundation
import Testing
@testable import AnyRouter

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// A folder standing in for the app's workspace, removed when the test ends.
private struct Folder {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "find-files-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func put(_ path: String, _ data: Data, modified: String? = nil) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: instant(modified)], ofItemAtPath: url.path) }
    }

    func put(_ path: String, _ text: String, modified: String? = nil) throws {
        try put(path, Data(text.utf8), modified: modified)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    var tool: FindFilesTool {
        let url = root
        return FindFilesTool(root: { url }, timeZone: TimeZone(identifier: "UTC")!)
    }

    func find(_ query: String, limit: Int? = nil) async throws -> String {
        let limitJSON = limit.map { #","limit":\#($0)"# } ?? ""
        let arguments = try #require(JSONValue.parse(#"{"query":"\#(query)"\#(limitJSON)}"#))
        return try await tool.run(arguments)
    }
}

/// Device tools D5: a model finds what the chats saved in the workspace by words in a name or in the text, and reads
/// nothing outside that folder.
struct FindFilesToolTests {
    @Test func aNameAndATextBothMatchAndTheNewestFileComesFirst() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("notes/visa-checklist.md", "ab", modified: "2026-11-20T10:00:00Z")
        try folder.put("budget.txt", "rent due 5 Dec; visa fee 120", modified: "2026-11-25T10:00:00Z")
        try folder.put("readme", "hello", modified: "2026-11-26T10:00:00Z")
        #expect(try await folder.find("visa") == """
            Found 2 files, newest first. Read one with workspace_read:
            - budget.txt (28 B, 25 Nov 2026): “rent due 5 Dec; visa fee 120”
            - notes/visa-checklist.md (2 B, 20 Nov 2026)
            """)
    }

    @Test func everyWordMustBeInTheNameOrEveryWordInTheTextAndCaseDoesNotMatter() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("notes/visa-checklist.md", "ab", modified: "2026-11-20T10:00:00Z")
        try folder.put("budget.txt", "Rent due 5 Dec; Visa FEE 120", modified: "2026-11-25T10:00:00Z")
        let both = try await folder.find("visa fee")
        #expect(both.hasPrefix("Found 1 file, newest first.") && both.contains("- budget.txt (") && !both.contains("checklist"))
        let shouted = try await folder.find("VISA")
        #expect(shouted.hasPrefix("Found 2 files"))
    }

    @Test func aMatchShowsTheWordsAroundItOnOneLine() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        let before = String(repeating: "x", count: 60), after = String(repeating: "y", count: 60)
        try folder.put("long.txt", "\(before)\nvisa\n\(after)", modified: "2026-11-25T10:00:00Z")
        let text = try await folder.find("visa")
        #expect(text.contains("“\(String(repeating: "x", count: 39)) visa \(String(repeating: "y", count: 39))”"))
    }

    @Test func hiddenFilesAndFoldersAreNotSearched() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put(".secret/visa.txt", "visa")
        try folder.put("dir/.hidden-visa", "visa")
        #expect(try await folder.find("visa") == "No saved file has “visa” in its name or text.")
    }

    @Test func aBigFileAndANonTextFileAreMatchedByNameOnly() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("big.txt", Data(repeating: UInt8(ascii: "a"), count: FindFilesTool.maxTextBytes) + Data("visa".utf8))
        try folder.put("scan.bin", Data([0xFF, 0xFE, 0x00]), modified: "2026-11-25T10:00:00Z")
        try folder.put("empty.txt", "")
        #expect(try await folder.find("visa") == "No saved file has “visa” in its name or text.")
        #expect(try await folder.find("scan") == """
            Found 1 file, newest first. Read one with workspace_read:
            - scan.bin (3 B, 25 Nov 2026)
            """)
    }

    @Test func aLimitKeepsTheNewestAndSaysHowManyMatched() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("a.log", "1", modified: "2026-11-01T10:00:00Z")
        try folder.put("b.log", "1", modified: "2026-11-03T10:00:00Z")
        try folder.put("c.log", "1", modified: "2026-11-02T10:00:00Z")
        #expect(try await folder.find("log", limit: 2) == """
            Found 3 files, showing the newest 2. Read one with workspace_read:
            - b.log (1 B, 3 Nov 2026)
            - c.log (1 B, 2 Nov 2026)
            """)
        #expect(try await folder.find("log", limit: 0).hasPrefix("Found 3 files, showing the newest 1."))
    }

    @Test func bigFilesShowTheirSizeInKilobytes() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("data.csv", Data(repeating: UInt8(ascii: "a"), count: 12_400), modified: "2026-11-25T10:00:00Z")
        #expect(try await folder.find("data") == """
            Found 1 file, newest first. Read one with workspace_read:
            - data.csv (12 KB, 25 Nov 2026)
            """)
    }

    @Test func nothingFoundAndAMissingFolderAreOneSentence() async throws {
        let folder = try Folder()
        folder.remove()
        #expect(try await folder.find("zzz") == "No saved file has “zzz” in its name or text.")
    }

    @Test func aWalkStopsAfterTheFirstFiveThousandFiles() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        for index in 0...FindFilesTool.maxVisited { try folder.put("f\(index).txt", "") }
        let found = try await folder.find("f1", limit: 1)
        #expect(found.hasSuffix("\nOnly the first 5000 files were looked at."))
        #expect(try await folder.find("zzz") == "No saved file has “zzz” in its name or text.\nOnly the first 5000 files were looked at.")
    }

    @Test func aCallWithoutWordsIsASentence() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        await #expect(throws: BuiltInToolError("Missing the \"query\" argument.")) { try await folder.tool.run(.object([:])) }
        await #expect(throws: BuiltInToolError("The \"query\" argument has no words.")) { try await folder.tool.run(.object(["query": .string("  ")])) }
    }

    @Test func everySearchAsksOnACardBecauseNoSystemSettingStandsBehindIt() async throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.put("budget.txt", "visa", modified: "2026-11-25T10:00:00Z")
        let system = SystemDevicePermissions()
        #expect(system.status(of: .files) == .notDetermined)
        #expect(await system.request(.files) == .granted)
        #expect(system.status(of: .files) == .notDetermined, "an answer is never kept: the next search asks again")

        let card = FakeCard(.allowOnce)
        let host = AgentToolHost(
            builtIns: [folder.tool], search: nil, mcp: nil, approver: card,
            permissions: DevicePermissionBroker(system: FakeDeviceSystem(.notDetermined)))
        let result = await host.execute(ToolCall(id: "c1", name: "find_files", argumentsJSON: #"{"query":"visa"}"#))
        #expect(!result.isError && result.text.contains("- budget.txt ("))
        #expect(card.requests.map(\.reason) == ["AnyRouter wants to search the files your chats saved to answer this."])

        let refusing = FakeCard(.deny)
        let denied = AgentToolHost(
            builtIns: [folder.tool], search: nil, mcp: nil, approver: refusing,
            permissions: DevicePermissionBroker(system: FakeDeviceSystem(.notDetermined)))
        let no = await denied.execute(ToolCall(id: "c2", name: "find_files", argumentsJSON: #"{"query":"visa"}"#))
        #expect(no == ToolResult(callID: "c2", name: "find_files", text: ToolResult.deniedText, isError: true))
    }
}

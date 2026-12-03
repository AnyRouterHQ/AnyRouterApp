import Foundation
import Testing
@testable import AnyRouter

/// The digest's words are part of every later request, so each one is pinned here as it was written before the tool
/// looks moved into one table. A changed string here changes what the model is sent.
struct ToolLookLogicTests {
    private func step(_ name: String, _ arguments: String = "{}", done: Bool) -> ToolStep {
        ToolStep(call: ToolCall(id: "1", name: name, argumentsJSON: arguments),
                 result: done ? ToolResult(callID: "1", name: name, text: "ok", isError: false) : nil)
    }

    @Test func theDigestSaysWhatEachToolDidInTheSameWordsAsBefore() {
        let post = #"{"url":"https://x.com/swiftlang/status/123"}"#
        let long = String(repeating: "a", count: 70)
        let longDigest = "Searching the web for “" + String(repeating: "a", count: 60) + "…”"
        let cases: [(name: String, arguments: String, done: Bool, digest: String)] = [
            ("web_search", "{}", false, "Searching the web"),
            ("web_search", #"{"query":"swift 7"}"#, true, "Searched the web for “swift 7”"),
            ("web_search", #"{"query":"  "}"#, true, "Searched the web"),
            ("web_search", #"{"query":"\#(long)"}"#, false, longDigest),
            ("fetch_url", #"{"url":"https://example.com/docs/a?x=1"}"#, false, "Reading example.com/docs/a"),
            ("fetch_url", "{}", true, "Read a page"),
            ("fetch_url", #"{"url":"nope"}"#, true, "Read a page"),
            ("fetch_url", post, true, "Read x.com/swiftlang/status/123"),
            ("calculator", #"{"expression":"2 + 2"}"#, false, "Calculating 2 + 2"),
            ("calculator", "{}", true, "Calculated a result"),
            ("Calculator", #"{"expression":"1+1"}"#, true, "Calculated 1+1"),
            ("current_date_time", "{}", false, "Checking the date and time"),
            ("current_date_time", "{}", true, "Checked the date and time"),
            ("read_attachment", #"{"name":"notes.txt"}"#, false, "Reading notes.txt"),
            ("read_attachment", "{}", true, "Read the attachments"),
            ("ocr_image", "{}", false, "Reading text in the photos"),
            ("ocr_image", #"{"name":"receipt.jpg"}"#, true, "Read text in receipt.jpg"),
            ("read_skill", #"{"name":"trip-planner"}"#, true, "Used read_skill"),
            ("read_skill", "{}", false, "Using read_skill"),
            ("memory", #"{"action":"add"}"#, true, "Used memory"),
            ("notes", #"{"items":["a"]}"#, true, "Used notes"),
            ("search_chats", #"{"query":"visa"}"#, true, "Searched the web"),
            ("search_chats", "{}", false, "Searching the web"),
            ("decide", #"{"question":"Which one?"}"#, true, "Used decide"),
            ("delegate_task", #"{"task":"x"}"#, true, "Used delegate_task"),
            ("propose_skill", "{}", false, "Using propose_skill"),
            ("firecrawl_search", #"{"query":"swift"}"#, true, "Searched the web"),
            ("web_search_exa", #"{"query":"swift"}"#, false, "Searching the web"),
            ("firecrawl_scrape", "{}", true, "Used firecrawl_scrape"),
            ("acme_get_invoice", #"{"id":"7"}"#, true, "Used acme_get_invoice"),
            ("List_Models", "{}", true, "Used List_Models"),
        ]
        for item in cases {
            let digest = ToolRowLogic.digestTitle(for: step(item.name, item.arguments, done: item.done))
            #expect(Data(digest.utf8) == Data(item.digest.utf8), "\(item.name) \(item.arguments) done: \(item.done)")
        }
    }

    @Test func aRowTitleFallsBackToTheToolsOwnWordsWithoutItsArgument() {
        #expect(ToolRowLogic.title(for: step("read_skill", done: false)) == "Reading a skill")
        #expect(ToolRowLogic.title(for: step("read_skill", done: true)) == "Used a skill")
        #expect(ToolRowLogic.title(for: step("calculator", done: false)) == "Calculating a result")
        #expect(ToolRowLogic.title(for: step("ocr_image", done: false)) == "Reading text in the photos")
        #expect(ToolRowLogic.title(for: step("ocr_image", #"{"name":"receipt.jpg"}"#, done: true)) == "Read text in receipt.jpg")
        #expect(ToolRowLogic.title(for: step("memory", #"{"action":"list"}"#, done: true)) == "Used memory")
        #expect(ToolRowLogic.title(for: step("memory", done: false)) == "Using memory")
        #expect(ToolRowLogic.title(for: step("notes", done: false)) == "Writing a note")
        #expect(ToolRowLogic.title(for: step("Calculator", #"{"expression":"1+1"}"#, done: true)) == "Calculated 1+1")
    }

    @Test func onlyTheDevicesOwnToolsGetTheirNameSymbolAndArgumentLine() {
        let post = ToolCall(id: "1", name: "fetch_url", argumentsJSON: #"{"url":"https://x.com/swiftlang/status/123"}"#)
        #expect(ToolRowLogic.summary(for: post) == "x.com/swiftlang/status/123", "the argument line shows the link, not the post wording")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "web_search", argumentsJSON: #"{"query":"visa"}"#)) == "visa")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "ocr_image", argumentsJSON: #"{"a":"q","name":"r.jpg"}"#)) == "r.jpg")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "search_chats", argumentsJSON: #"{"query":"visa"}"#)) == "visa")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "read_skill", argumentsJSON: #"{"a":"first","name":"trip"}"#)) == "first")
        #expect(ToolRowLogic.displayName(for: "search_chats") == "Search chats")
        #expect(ToolRowLogic.displayName(for: "read_skill") == "Read skill")
        #expect(ToolRowLogic.displayName(for: "Web_Search") == "Web search")
        #expect(ToolRowLogic.symbol(for: "WEB_SEARCH") == "magnifyingglass")
    }

    @Test func theChainSummaryGroupsOnlyTheDevicesOwnToolsByWhatTheyDid() {
        let steps = ["search_chats", "notes", "read_skill"].enumerated().map { index, name in
            ToolStep(call: ToolCall(id: "\(index)", name: name, argumentsJSON: "{}"),
                     result: ToolResult(callID: "\(index)", name: name, text: "ok", isError: false))
        }
        #expect(ToolSummary.text(for: steps) == "Searched the web, used Notes, and 1 more step")
    }
}

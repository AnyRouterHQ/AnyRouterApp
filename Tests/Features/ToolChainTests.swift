import Foundation
import Testing
@testable import AnyRouter

struct ToolChainTests {
    private func makeStep(_ id: String, _ name: String = "web_search", args: String = "{}",
                          result: ToolResult? = nil) -> ToolStep {
        ToolStep(call: ToolCall(id: id, name: name, argumentsJSON: args), result: result)
    }

    private func ok(_ id: String, _ name: String = "web_search") -> ToolResult {
        ToolResult(callID: id, name: name, text: "fine", isError: false)
    }

    private func failed(_ id: String, text: String = "boom") -> ToolResult {
        ToolResult(callID: id, name: "web_search", text: text, isError: true)
    }

    @Test func rowsKeepTheOrderOfTheCalls() {
        let chain = ToolChain(steps: [makeStep("b"), makeStep("a"), makeStep("c")], answerStarted: false)
        #expect(chain.rows.map(\.id) == ["b", "a", "c"])
    }

    @Test func aCallWithoutAResultIsRunningThenDoneOrFailedOrCancelled() {
        func status(_ result: ToolResult?) -> TraceStatus {
            ToolChain(steps: [makeStep("1", result: result)], answerStarted: false).rows[0].status
        }
        #expect(status(nil) == .running)
        #expect(status(ok("1")) == .done)
        #expect(status(failed("1")) == .failed)
        #expect(status(failed("1", text: ToolRowLogic.cancelledText)) == .cancelled)
    }

    @Test func aDeniedCallIsItsOwnStatusAndSaysSo() {
        let step = makeStep("1", result: failed("1", text: ToolResult.deniedText))
        #expect(ToolChain(steps: [step], answerStarted: false).rows[0].status == .denied)
        #expect(ToolRowLogic.title(for: step).hasSuffix(" not allowed"))
    }

    /// A folded chain hides the calls that worked, never the ones that failed or were not allowed.
    @Test func failedAndDeniedCallsStayVisibleAfterTheChainFolds() {
        let steps = [
            makeStep("ok", result: ok("ok")), makeStep("bad", result: failed("bad")),
            makeStep("no", result: failed("no", text: ToolResult.deniedText)),
            makeStep("stop", result: failed("stop", text: ToolRowLogic.cancelledText)),
        ]
        let folded = ToolChain(steps: steps, answerStarted: true)
        #expect(folded.isCollapsed)
        #expect(folded.foldedRows.map(\.id) == ["bad", "no"])
        #expect(ToolChain(steps: steps, answerStarted: false).foldedRows.count == 4, "open, every call is a row")
    }

    @Test func everyTraceStatusHasWordsForVoiceOver() {
        let all: [TraceStatus] = [.running, .awaitingApproval, .done, .failed, .denied, .cancelled]
        #expect(Set(all.map(\.accessibilityText)).count == all.count)
        #expect(all.filter(\.staysVisible) == [.failed, .denied])
    }

    @Test func theChainStaysOpenUntilTheAnswerStarts() {
        let steps = [makeStep("1", result: ok("1")), makeStep("2", result: ok("2"))]
        #expect(!ToolChain(steps: steps, answerStarted: false).isCollapsed)
        #expect(ToolChain(steps: steps, answerStarted: true).isCollapsed)
    }

    @Test func aRunningCallKeepsTheChainOpenEvenAfterTheAnswerStarted() {
        let steps = [makeStep("1", result: ok("1")), makeStep("2")]
        #expect(!ToolChain(steps: steps, answerStarted: true).isCollapsed)
    }

    @Test func noCallsIsNeverACollapsedChain() {
        #expect(!ToolChain(steps: [], answerStarted: true).isCollapsed)
    }

    @Test func aFinishedChainIsNamedByWhatItDidAndFailuresAreCountedAtTheEnd() {
        let one = [makeStep("1", result: ok("1"))]
        #expect(ToolChain.heading(steps: one, failed: 0, running: false) == "Searched the web")
        let oneFailed = [makeStep("1", result: ok("1")), makeStep("2", result: failed("2"))]
        #expect(ToolChain.heading(steps: oneFailed, failed: 1, running: false) == "Searched the web (1 failed)")
    }

    @Test func aRunningChainSaysHowManyToolsAreInUse() {
        #expect(ToolChain(steps: [makeStep("1")], answerStarted: false).heading == "Using 1 tool")
        #expect(ToolChain(steps: [makeStep("1"), makeStep("2")], answerStarted: false).heading == "Using 2 tools")
    }

    @Test func aRowNamesTheToolAndSummarisesItsArgument() {
        let search = makeStep("1", args: #"{"query":"swift 7"}"#)
        let row = ToolChain(steps: [search], answerStarted: false).rows[0]
        #expect(row.name == "Web search")
        #expect(row.summary == "swift 7")
        #expect(row.icon == .symbol("magnifyingglass"))
        #expect(row.title == "Searching the web for “swift 7”")
    }

    @Test func pagesShowHostAndPathAndOtherToolsTheirFirstTextArgument() {
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "fetch_url", argumentsJSON: #"{"url":"https://example.com/a?b=1"}"#)) == "example.com/a")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "search_docs", argumentsJSON: #"{"topic":"actors","n":3}"#)) == "actors")
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "current_date_time", argumentsJSON: "{}")) == nil)
        #expect(ToolRowLogic.summary(for: ToolCall(id: "1", name: "calculator", argumentsJSON: "not json")) == nil)
    }

    @Test func toolIdsAreSpelledOutAndUnknownToolsGetAWrench() {
        #expect(ToolRowLogic.displayName(for: "search_docs") == "Search docs")
        #expect(ToolRowLogic.displayName(for: "list-files") == "List files")
        #expect(ToolRowLogic.symbol(for: "search_docs") == "magnifyingglass")
        #expect(ToolRowLogic.symbol(for: "deploy") == "wrench.and.screwdriver")
        #expect(ToolRowLogic.symbol(for: "calculator") == "plusminus")
        #expect(ToolRowLogic.symbol(for: "fetch_url") == "globe")
        #expect(ToolRowLogic.symbol(for: "current_date_time") == "clock")
        #expect(ToolRowLogic.symbol(for: "read_attachment") == "paperclip")
        #expect(ToolRowLogic.symbol(for: "ocr_image") == "text.viewfinder")
        #expect(ToolRowLogic.displayName(for: "ocr_image") == "Text in photos")
    }

    @Test func longArgumentsAndResultsAreCutUntilShowMore() {
        #expect(!ToolRowLogic.exceedsPreview("short"))
        #expect(ToolRowLogic.exceedsPreview(String(repeating: "x", count: 401)))
        #expect(ToolRowLogic.exceedsPreview("1\n2\n3\n4\n5\n6\n7"))
        #expect(!ToolRowLogic.exceedsPreview("1\n2\n3\n4\n5\n6"))
    }

    /// Same icon as Settings > Integrations and the @ list: the source's logo for a tool it lists.
    @Test func aListedToolShowsItsSourcesLogoAndTitle() {
        let row = ToolChain(steps: [makeStep("1", "web_search_exa", args: #"{"query":"actors"}"#)], answerStarted: false).rows[0]
        #expect(row.icon == ToolSourceCatalog.exa.icon)
        #expect(row.icon == .asset("Logo-exa"))
        #expect(row.name == "Search the web")
        #expect(row.summary == "actors")
    }

    @Test func everyListedToolOfAPublicSourceMapsToItsSourceIcon() {
        for source in ToolSourceCatalog.publicSources {
            for tool in source.tools { #expect(ToolRowLogic.icon(for: tool.name) == source.icon, "\(tool.name)") }
        }
    }

    @Test func aToolWithoutALogoGetsASymbolFromItsNameAndBuiltInsKeepTheirOwn() {
        #expect(ToolRowLogic.icon(for: "crawl_site") == .symbol("point.3.connected.trianglepath.dotted"))
        #expect(ToolRowLogic.icon(for: "calculator") == .symbol("plusminus"))
        #expect(ToolRowLogic.icon(for: "deploy") == .symbol("wrench.and.screwdriver"))
    }

    private func sourcedStep(_ name: String, source: String?) -> ToolStep {
        ToolStep(call: ToolCall(id: "1", name: name, argumentsJSON: "{}"), result: nil, sourceID: source)
    }

    @Test func theSourceNotedAtCallTimeDecidesTheIcon() {
        func icon(_ name: String, _ source: String?) -> ToolSource.Icon {
            ToolChain(steps: [sourcedStep(name, source: source)], answerStarted: false).rows[0].icon
        }
        // AnyRouter tools show the AnyRouter mark, whatever they are called.
        #expect(icon("get_credits", ToolSourceCatalog.anyRouter.id) == ToolSourceCatalog.anyRouter.icon)
        // A custom server shows the server icon, whatever its tool is called.
        #expect(icon("web_search_exa", "my-server") == ToolSourceCatalog.customIcon)
        #expect(icon("calendar_lookup", "my-server") == .symbol("server.rack"))
        #expect(icon("anything", ToolSourceCatalog.exa.id) == ToolSourceCatalog.exa.icon)
        #expect(icon("calculator", ToolSourceCatalog.device.id) == .symbol("plusminus"))
        #expect(icon("web_search_exa", nil) == ToolSourceCatalog.exa.icon)
        #expect(icon("deploy", nil) == .symbol("wrench.and.screwdriver"))
    }

    @Test func aStepSavedWithoutASourceStillDecodes() throws {
        let old = #"{"call":{"id":"1","name":"calculator","argumentsJSON":"{}"}}"#
        let decoded = try JSONDecoder().decode(ToolStep.self, from: Data(old.utf8))
        #expect(decoded.sourceID == nil)
        let withSource = ToolStep(call: decoded.call, result: nil, sourceID: "exa")
        let again = try JSONDecoder().decode(ToolStep.self, from: JSONEncoder().encode(withSource))
        #expect(again.sourceID == "exa")
    }

    private func title(_ name: String, _ args: String, done: Bool) -> String {
        let call = ToolCall(id: "1", name: name, argumentsJSON: args)
        let result = done ? ToolResult(callID: "1", name: name, text: "x", isError: false) : nil
        return ToolRowLogic.title(for: ToolStep(call: call, result: result))
    }

    @Test func eachToolSaysWhatItDidWhileRunningAndWhenDone() {
        #expect(title("web_search", "{}", done: false) == "Searching the web")
        #expect(title("web_search", "{}", done: true) == "Searched the web")
        #expect(title("web_search", #"{"query":"a"}"#, done: true) == "Searched the web for “a”")
        #expect(title("fetch_url", #"{"url":"https://example.com/x"}"#, done: false) == "Reading example.com/x")
        #expect(title("fetch_url", "{}", done: true) == "Read a page")
        #expect(title("calculator", #"{"expression":"2+2"}"#, done: true) == "Calculated 2+2")
        #expect(title("calculator", "{}", done: false) == "Calculating a result")
        #expect(title("current_date_time", "{}", done: false) == "Checking the date and time")
        #expect(title("current_date_time", "{}", done: true) == "Checked the date and time")
        #expect(title("read_attachment", #"{"name":"a.txt"}"#, done: true) == "Read a.txt")
        #expect(title("read_attachment", "{}", done: false) == "Reading the attachments")
        #expect(title("ocr_image", #"{"name":"bill.jpg"}"#, done: true) == "Read text in bill.jpg")
        #expect(title("ocr_image", "{}", done: false) == "Reading text in the photos")
        #expect(title("search_docs", "{}", done: false) == "Searching the web")
        #expect(title("search_docs", "{}", done: true) == "Searched the web")
        #expect(title("deploy", "{}", done: false) == "Using deploy")
        #expect(title("deploy", "{}", done: true) == "Used deploy")
    }

    @Test func aFailedOrCancelledCallSaysSoAtTheEndOfTheSentence() {
        let call = ToolCall(id: "1", name: "calculator", argumentsJSON: #"{"expression":"1/0"}"#)
        let failed = ToolStep(call: call, result: ToolResult(callID: "1", name: "calculator", text: "bad", isError: true))
        let cancelled = ToolStep(call: call, result: ToolResult(callID: "1", name: "calculator", text: ToolRowLogic.cancelledText, isError: true))
        #expect(ToolRowLogic.title(for: failed) == "Calculated 1/0 failed")
        #expect(ToolRowLogic.title(for: cancelled) == "Calculated 1/0 cancelled")
    }

    @Test func theSummaryHasEveryBuiltInArgumentAndNilWhenNothingReadable() {
        func summary(_ name: String, _ args: String) -> String? {
            ToolRowLogic.summary(for: ToolCall(id: "1", name: name, argumentsJSON: args))
        }
        #expect(summary("web_search", #"{"query":"swift"}"#) == "swift")
        #expect(summary("web_search", "{}") == nil)
        #expect(summary("fetch_url", "{}") == nil)
        #expect(summary("calculator", #"{"expression":"2+2"}"#) == "2+2")
        #expect(summary("read_attachment", #"{"name":"a.txt"}"#) == "a.txt")
        #expect(summary("ocr_image", #"{"name":"bill.jpg"}"#) == "bill.jpg")
        #expect(summary("deploy", #"{"count":3}"#) == nil)
        #expect(summary("deploy", #"{"target":"  prod  "}"#) == "prod")
        #expect(summary("deploy", #"{"target":"   "}"#) == nil)
    }

    @Test func aLongArgumentIsCutWithAnEllipsis() {
        let long = String(repeating: "word ", count: 30)
        let summary = ToolRowLogic.summary(for: ToolCall(id: "1", name: "web_search", argumentsJSON: "{\"query\":\"\(long)\"}"))
        #expect(summary?.hasSuffix("…") == true)
        #expect((summary?.count ?? 0) <= ToolRowLogic.maxTitleArgument + 1)
    }

    private func finished(_ name: String, _ args: String = "{}", text: String = "ok", source: String? = nil) -> ToolStep {
        ToolStep(call: ToolCall(id: "1", name: name, argumentsJSON: args),
                 result: ToolResult(callID: "1", name: name, text: text, isError: false), sourceID: source)
    }

    private func running(_ name: String, _ args: String = "{}") -> ToolStep {
        ToolStep(call: ToolCall(id: "1", name: name, argumentsJSON: args), result: nil)
    }

    @Test func theAppsOwnToolsGetASentenceEach() {
        #expect(ToolRowLogic.title(for: running("read_skill", #"{"name":"trip-planner"}"#)) == "Reading the skill trip-planner")
        #expect(ToolRowLogic.title(for: finished("read_skill", #"{"name":"trip-planner"}"#)) == "Used the skill trip-planner")
        #expect(ToolRowLogic.title(for: finished("memory", #"{"action":"add","text":"x"}"#)) == "Saved a memory")
        #expect(ToolRowLogic.title(for: finished("memory", #"{"action":"search","query":"x"}"#)) == "Searched your memories")
        #expect(ToolRowLogic.title(for: finished("memory", #"{"action":"remove","id":"1"}"#)) == "Forgot a memory")
        #expect(ToolRowLogic.title(for: finished("search_chats", #"{"query":"visa"}"#)) == "Searched your chats for “visa”")
        #expect(ToolRowLogic.title(for: running("search_chats", #"{"query":"visa"}"#)) == "Searching your chats for “visa”")
        #expect(ToolRowLogic.title(for: finished("notes", #"{"items":["a"]}"#)) == "Wrote a note")
        #expect(ToolRowLogic.title(for: finished("decide")) == "Asked a decision model")
        #expect(ToolRowLogic.title(for: finished("delegate_task", #"{"task":"x"}"#)) == "Handed a task to a helper")
        #expect(ToolRowLogic.title(for: finished("propose_skill")) == "Proposed a skill")
        #expect(ToolRowLogic.title(for: running("alarm_set", #"{"time":"06:30","repeat":"weekdays"}"#)) == "Setting an alarm for 06:30")
        #expect(ToolRowLogic.title(for: finished("alarm_set", #"{"time":"06:30"}"#)) == "Set an alarm for 06:30")
        #expect(ToolRowLogic.title(for: finished("alarm_set")) == "Set an alarm")
        #expect(ToolRowLogic.title(for: running("alarm_list")) == "Checking alarms")
        #expect(ToolRowLogic.title(for: finished("alarm_list")) == "Checked alarms")
        #expect(ToolRowLogic.title(for: finished("alarm_cancel", #"{"id":"3f2a9c1b"}"#)) == "Cancelled an alarm")
        #expect(ToolRowLogic.title(for: running("alarm_cancel")) == "Cancelling an alarm")
        #expect(ToolRowLogic.title(for: running("find_photos")) == "Looking through your photos")
        #expect(ToolRowLogic.title(for: finished("find_photos")) == "Looked through your photos")
        #expect(ToolRowLogic.title(for: running("find_files", #"{"query":"visa"}"#)) == "Searching your files for “visa”")
        #expect(ToolRowLogic.title(for: finished("find_files")) == "Searched your files")
    }

    @Test func aPostLinkNamesItsAuthor() {
        let post = #"{"url":"https://x.com/swiftlang/status/123?s=20"}"#
        #expect(ToolRowLogic.title(for: finished("fetch_url", post)) == "Read a post by @swiftlang")
        #expect(ToolRowLogic.title(for: running("fetch_url", post)) == "Reading a post by @swiftlang")
        #expect(ToolRowLogic.title(for: finished("fetch_url", #"{"url":"https://x.com/swiftlang"}"#)) == "Read x.com/swiftlang")
    }

    @Test func mcpToolsAreSpelledOutWithoutTheServerName() {
        #expect(ToolRowLogic.title(for: finished("firecrawl_scrape")) == "Scraped a page")
        #expect(ToolRowLogic.title(for: running("firecrawl_scrape")) == "Scraping a page")
        #expect(ToolRowLogic.title(for: finished("firecrawl_search", #"{"query":"swift"}"#)) == "Searched the web for “swift”")
        #expect(ToolRowLogic.title(for: finished("firecrawl_extract_data")) == "Used extract data")
        #expect(ToolRowLogic.title(for: finished("acme_get_invoice", source: "acme")) == "Used get invoice")
        #expect(ToolRowLogic.title(for: finished("get_invoice", source: "acme")) == "Used get invoice")
    }

    @Test func theDigestKeepsTheOldWordsForTheNewlyPhrasedTools() {
        let steps = [finished("read_skill", #"{"name":"trip-planner"}"#), finished("memory", #"{"action":"add"}"#),
                     finished("search_chats", #"{"query":"visa"}"#)]
        #expect(ToolDigestLogic.digest(steps) == "[Tools: Used read_skill; Used memory; Searched the web]")
        let more = [finished("notes"), finished("decide"), finished("delegate_task")]
        #expect(ToolDigestLogic.digest(more) == "[Tools: Used notes; Used decide; Used delegate_task]")
        #expect(ToolDigestLogic.digest([finished("propose_skill"), finished("firecrawl_scrape"), finished("firecrawl_extract_data")])
                == "[Tools: Used propose_skill; Used firecrawl_scrape; Used firecrawl_extract_data]")
        #expect(ToolDigestLogic.digest([finished("fetch_url", #"{"url":"https://x.com/swiftlang/status/123"}"#)])
                == "[Tools: Read x.com/swiftlang/status/123]")
        #expect(ToolRowLogic.digestTitle(for: running("read_skill")) == "Using read_skill")
    }

    @Test func aFinishedCallShowsAHintWhereTheResultSaysItForSure() {
        let page = "URL: https://example.com/a\nTitle: Typed throws\n\nBody"
        #expect(ToolRowLogic.resultHint(for: finished("fetch_url", text: page)) == "example.com · Typed throws")
        #expect(ToolRowLogic.resultHint(for: finished("fetch_url", text: "URL: https://example.com/a\n\nBody")) == nil)
        let results = "1. A https://a.example/x\n2. B https://b.example/y (see https://a.example/x)"
        #expect(ToolRowLogic.resultHint(for: finished("web_search", text: results)) == "2 results")
        #expect(ToolRowLogic.resultHint(for: finished("web_search", text: "https://a.example/x")) == "1 result")
        #expect(ToolRowLogic.resultHint(for: finished("web_search", text: "nothing")) == nil)
        #expect(ToolRowLogic.resultHint(for: finished("calculator", text: "4")) == "= 4")
        #expect(ToolRowLogic.resultHint(for: running("calculator")) == nil)
        let failed = ToolStep(call: ToolCall(id: "1", name: "calculator", argumentsJSON: "{}"),
                              result: ToolResult(callID: "1", name: "calculator", text: "Division by zero.", isError: true))
        #expect(ToolRowLogic.resultHint(for: failed) == nil)
        #expect(ToolChain(steps: [finished("calculator", text: "4")], answerStarted: false).rows[0].resultHint == "= 4")
    }

    @Test func aJSONResultIsIndentedAndOtherTextIsNot() {
        #expect(ToolRowLogic.displayResult(#"{"b":1,"a":[2]}"#).contains("\n"))
        #expect(ToolRowLogic.displayResult(#"{"b":1,"a":[2]}"#).hasPrefix("{\n"))
        #expect(ToolRowLogic.displayResult("1.5e+20") == "1.5e+20")
        #expect(ToolRowLogic.displayResult("plain text") == "plain text")
    }

    @Test func aLongLinkKeepsItsEndInTheRow() {
        let url = "https://example.com/" + String(repeating: "a", count: 80) + "/final-page"
        let summary = ToolRowLogic.summary(for: ToolCall(id: "1", name: "fetch_url", argumentsJSON: "{\"url\":\"\(url)\"}"))
        #expect(summary?.count == ToolRowLogic.maxTitleArgument)
        #expect(summary?.hasPrefix("example.com/") == true)
        #expect(summary?.hasSuffix("final-page") == true)
        #expect(summary?.contains("…") == true)
    }

    @Test func aRowWithoutItsMainArgumentStillReadsAsASentence() {
        #expect(ToolRowLogic.title(for: finished("search_chats")) == "Searched your chats")
        #expect(ToolRowLogic.title(for: running("search_chats")) == "Searching your chats")
        #expect(ToolRowLogic.title(for: finished("fetch_url")) == "Read a page")
        #expect(ToolRowLogic.digestTitle(for: finished("fetch_url")) == "Read a page")
        #expect(ToolDigestLogic.digest([finished("fetch_url")]) == "[Tools: Read a page]")
    }

    @Test func onlyAPostLinkWithAValidHandleNamesAnAuthor() {
        let handle = #"{"url":"https://twitter.com/swift_lang2/status/9"}"#
        #expect(ToolRowLogic.title(for: finished("fetch_url", handle)) == "Read a post by @swift_lang2")
        let notAHandle = #"{"url":"https://x.com/swift.lang/status/9"}"#
        #expect(ToolRowLogic.title(for: finished("fetch_url", notAHandle)) == "Read x.com/swift.lang/status/9")
        let webLink = #"{"url":"https://x.com/i/status/9"}"#
        #expect(ToolRowLogic.title(for: finished("fetch_url", webLink)) == "Read x.com/i/status/9")
    }

    @Test func aPageWithATitleButNoAddressHintsTheTitleAlone() {
        #expect(ToolRowLogic.resultHint(for: finished("fetch_url", text: "Title: Typed throws\n\nBody")) == "Typed throws")
    }
}

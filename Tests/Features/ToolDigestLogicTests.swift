import Foundation
import Testing
@testable import AnyRouter

struct ToolDigestLogicTests {
    private func step(_ name: String, _ arguments: String) -> ToolStep {
        ToolStep(call: ToolCall(id: UUID().uuidString, name: name, argumentsJSON: arguments),
                 result: ToolResult(callID: "", name: name, text: "ok", isError: false))
    }

    private let search = #"{"query":"Da Lat weather"}"#
    private let page = #"{"url":"https://example.com/page"}"#

    @Test func aReplyThatUsedToolsSaysWhatItDidInOneLine() {
        #expect(ToolDigestLogic.digest([]) == nil)
        #expect(ToolDigestLogic.digest([step("web_search", search), step("fetch_url", page)])
                == "[Tools: Searched the web for “Da Lat weather”; Read example.com/page]")
        let many = Array(repeating: step("fetch_url", page), count: 5)
        #expect(ToolDigestLogic.digest(many) == "[Tools: Read example.com/page; Read example.com/page; Read example.com/page; and 2 more]")
    }

    /// The digest is part of every later request, so its bytes are fixed: English words, no cost, whatever the app's
    /// language or the chat's (agent v2 U10). The app ships no translations and a test process cannot change its
    /// language, so the golden text is the check: nothing in it goes through String(localized:) or a price format.
    @Test func theDigestIsFixedEnglishWithoutCostForAnEnglishAndAVietnameseChat() {
        var decide = step("decide", #"{"question":"Which one?"}"#)
        decide.result?.costUSD = Decimal(string: "0.0004")
        #expect(ToolRowLogic.title(for: decide).hasSuffix(" \u{00B7} $0.0004"), "the row in the chat shows the cost")
        let english = [step("web_search", search), decide, step("calculator", #"{"expression":"2 + 2"}"#), step("fetch_url", page)]
        #expect(ToolDigestLogic.digest(english) == "[Tools: Searched the web for “Da Lat weather”; Used decide; Calculated 2 + 2; and 1 more]")
        let vietnamese = [step("web_search", #"{"query":"thời tiết Đà Lạt"}"#), step("web_search", #"{"query":"giá vé xe"}"#)]
        #expect(Data((ToolDigestLogic.digest(vietnamese) ?? "").utf8)
                == Data("[Tools: Searched the web for “thời tiết Đà Lạt”; Searched the web for “giá vé xe”]".utf8))
    }

    /// Device tools D1: what a row shows is the user's, never the model's, so the digest bytes stay the same.
    @Test func whatARowShowsLeavesTheDigestAlone() {
        let plain = [step("web_search", search), step("fetch_url", page)]
        var shown = plain
        shown[0].result?.display = .photos(["A1B2/L0/001"])
        shown[1].result?.display = .openSettings
        #expect(ToolDigestLogic.digest(shown) == ToolDigestLogic.digest(plain))
    }

    @Test func onlyRepliesWithStepsGetTheDigest() {
        let question = ModelMessage(role: .user, content: "Weather?")
        let answer = ModelMessage(role: .assistant, content: "Sunny.")
        let turns = ToolDigestLogic.turns([question, answer], steps: [answer.id: [step("web_search", search)], question.id: []])
        #expect(turns[0] == question)
        #expect(turns[1].content == "Sunny.\n\n[Tools: Searched the web for “Da Lat weather”]")
        #expect(turns[1].id == answer.id)
    }

    /// Agent v2 U5b: a reply with the rounds its run sent goes back as those rounds, not as its text and digest.
    @Test func aReplyWithTheRoundsItsRunSentGoesBackAsThoseRounds() {
        let answer = ModelMessage(role: .assistant, content: "Sunny.")
        let round = AgentRound(
            text: "", calls: [ToolCall(id: "c1", name: "web_search", argumentsJSON: search)],
            results: [ToolResult(callID: "c1", name: "web_search", text: "ok", isError: false)])
        let rounds = [round, AgentRound(text: "Sunny.", calls: [], results: [])]
        let turns = ToolDigestLogic.turns([answer], steps: [answer.id: [step("web_search", search)]], sent: [answer.id: rounds])
        #expect(turns[0].toolRounds == rounds)
        #expect(turns[0].id == answer.id && turns[0].createdAt == answer.createdAt && turns[0].content == "Sunny.")
        #expect(ToolDigestLogic.turns([answer], steps: [:], sent: [answer.id: []]) == [answer], "no rounds is no run")
    }
}

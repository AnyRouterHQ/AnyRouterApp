import Foundation
import Testing
@testable import AnyRouter

struct ReasoningSplitterTests {
    @Test func theAnswerOfATextIsWhatFollowsItsReasoning() {
        #expect(ReasoningSplitter.answer("<think>hmm</think>\nIt is 4.") == "It is 4.")
        #expect(ReasoningSplitter.answer("It is 4.") == "It is 4.")
        #expect(ReasoningSplitter.answer("<think>never closed").isEmpty)
    }

    private func run(_ pieces: [String]) -> ReasoningSplitter.Output {
        var splitter = ReasoningSplitter()
        var all = ReasoningSplitter.Output()
        for piece in pieces {
            let part = splitter.feed(piece)
            all.reasoning += part.reasoning
            all.text += part.text
        }
        let rest = splitter.finish()
        all.reasoning += rest.reasoning
        all.text += rest.text
        return all
    }

    @Test func aBlockAtTheStartIsReasoningAndTheRestIsTheAnswer() {
        #expect(run(["<think>plan</think>Answer"]) == .init(reasoning: "plan", text: "Answer"))
    }

    @Test func tagsCutAcrossPiecesNeverShowUpAsText() {
        let out = run(["<thi", "nk>ab", "c</th", "ink>\n\nHi"])
        #expect(out == .init(reasoning: "abc", text: "Hi"))
    }

    @Test func aTagCutAtEveryPositionGivesTheSameResult() {
        let whole = "<think>some thought</think>\nThe answer."
        for cut in 1..<whole.count {
            let index = whole.index(whole.startIndex, offsetBy: cut)
            let out = run([String(whole[..<index]), String(whole[index...])])
            #expect(out == .init(reasoning: "some thought", text: "The answer."), "cut at \(cut)")
        }
    }

    @Test func aBlockAfterTheFirstWordIsPartOfTheAnswer() {
        #expect(run(["Hello <think>x</think>"]) == .init(text: "Hello <think>x</think>"))
    }

    @Test func leadingWhitespaceBeforeTheTagIsAllowed() {
        #expect(run(["\n <think>x</think>y"]) == .init(reasoning: "x", text: "y"))
    }

    @Test func whitespaceBeforeTheFirstWordIsKeptWhenThereIsNoTag() {
        var splitter = ReasoningSplitter()
        #expect(splitter.feed("  ") == .init())
        #expect(splitter.feed("Hi") == .init(text: "  Hi"))
    }

    @Test func whitespaceBetweenTheBlockAndTheAnswerIsDroppedEvenWhenItArrivesAlone() {
        #expect(run(["<think>a</think>", "\n", "\n", "Hi"]) == .init(reasoning: "a", text: "Hi"))
    }

    @Test func anotherAngleBracketIsTextAtOnce() {
        #expect(run(["<b>bold</b>"]) == .init(text: "<b>bold</b>"))
    }

    @Test func aStreamThatEndsInsideAPartialOpeningTagKeepsItAsText() {
        #expect(run(["<th"]) == .init(text: "<th"))
    }

    @Test func theNextRoundCanOpenABlockOfItsOwn() {
        var splitter = ReasoningSplitter()
        #expect(splitter.feed("<think>one</th") == .init(reasoning: "one"))
        #expect(splitter.endRound() == .init(reasoning: "</th"))
        #expect(splitter.feed("<think>two</think>\n\nHi") == .init(reasoning: "two", text: "Hi"))
    }

    @Test func spaceBeforeACallWaitsForTheWordsOfTheNextRound() {
        var plain = ReasoningSplitter()
        #expect(plain.feed("\n") == .init())
        #expect(plain.endRound() == .init())
        #expect(plain.feed("Hi") == .init(text: "\nHi"))
        var thought = ReasoningSplitter()
        #expect(thought.feed("<think>a</think>\n\n") == .init(reasoning: "a"))
        #expect(thought.endRound() == .init())
        #expect(thought.feed("\nHi") == .init(text: "Hi"))
    }

    @Test func aBlockThatNeverClosesStaysReasoning() {
        #expect(run(["<think>abc</thi"]) == .init(reasoning: "abc</thi"))
    }
}

struct ReasoningRecorderTests {
    @Test func nothingIsRecordedUntilReasoningArrives() {
        var recorder = ReasoningRecorder()
        recorder.add("", at: 1)
        recorder.end(at: 2)
        #expect(recorder.trace == nil)
        #expect(!recorder.hasEnded)
    }

    @Test func theDurationRunsFromTheFirstWordToTheFirstEnd() {
        var recorder = ReasoningRecorder()
        recorder.add("a", at: 10)
        #expect(recorder.trace == ReasoningTrace(text: "a", durationMs: nil))
        recorder.add("b", at: 11)
        recorder.end(at: 22.4)
        recorder.end(at: 99)
        #expect(recorder.trace == ReasoningTrace(text: "ab", durationMs: 12_400))
        #expect(recorder.hasEnded)
    }

    @Test func aClockThatWentBackNeverGivesANegativeTime() {
        var recorder = ReasoningRecorder()
        recorder.add("a", at: 10)
        recorder.end(at: 5)
        #expect(recorder.trace?.durationMs == 0)
    }

    @Test func theRoundsOfAReplyWithToolsStayApartAndTheirTimesAddUp() {
        var recorder = ReasoningRecorder()
        recorder.add("Search for AnyRouter.", at: 10)
        recorder.endRound(at: 13)
        #expect(recorder.hasEnded)
        recorder.add("", at: 19)
        #expect(recorder.hasEnded, "nothing new was said")
        recorder.add("Let me ", at: 20)
        #expect(recorder.trace?.durationMs == nil, "it thinks again")
        recorder.add("read it.", at: 21)
        recorder.end(at: 22)
        #expect(recorder.trace == ReasoningTrace(text: "Search for AnyRouter.\n\nLet me read it.", durationMs: 5_000))
    }
}

struct ReasoningLogicTests {
    @Test func theWordsOfTwoRoundsGetABlankLineBetweenThem() {
        #expect(ReasoningLogic.gap(after: "AnyRouter.") == "\n\n")
        #expect(ReasoningLogic.gap(after: "Sending. ").isEmpty, "a space is there already")
        #expect(ReasoningLogic.gap(after: "").isEmpty, "nothing to keep apart")
    }

    @Test func theTitleSaysThinkingWhileItWritesAndTheTimeAfter() {
        #expect(ReasoningLogic.title(durationMs: nil, isStreaming: true) == "Thinking…")
        #expect(ReasoningLogic.title(durationMs: 12_000, isStreaming: false) == "Thought for 12s")
        #expect(ReasoningLogic.title(durationMs: nil, isStreaming: false) == "Thought")
    }

    @Test(arguments: [(0, "1s"), (400, "1s"), (1_499, "1s"), (12_000, "12s"), (59_400, "59s"), (60_000, "1m"), (125_000, "2m 5s")])
    func durationsReadInSecondsThenMinutes(ms: Int, text: String) {
        #expect(ReasoningLogic.duration(ms) == text)
    }
}

struct ReplyPartsTests {
    private let steps = [ToolStep(call: ToolCall(id: "1", name: "web_search", argumentsJSON: "{}"), result: nil)]

    @Test func theThoughtAndTheToolsAreOnePartBeforeTheAnswer() {
        let thought = ReasoningTrace(text: "hm", durationMs: 4_000)
        let parts = ReplyParts.make(reasoning: thought, steps: steps, content: "Answer", isStreaming: false)
        #expect(parts.map(\.id) == ["activity", "text"])
        #expect(parts.first == .activity(ReplyActivity(reasoning: thought, steps: steps)))
    }

    @Test func emptyPartsAreLeftOut() {
        #expect(ReplyParts.make(reasoning: nil, steps: [], content: "", isStreaming: true).isEmpty)
        #expect(ReplyParts.make(reasoning: nil, steps: [], content: "Hi", isStreaming: false) == [.text("Hi")])
    }

    @Test func theModelIsThinkingWhileTheReplyStreamsAndTheThoughtHasNoEnd() {
        let open = ReasoningTrace(text: "hm", durationMs: nil)
        let closed = ReasoningTrace(text: "hm", durationMs: 1_000)
        #expect(ReplyParts.make(reasoning: open, steps: [], content: "", isStreaming: true)
                == [.activity(ReplyActivity(reasoning: open, isThinking: true, isLive: true))])
        #expect(ReplyParts.make(reasoning: closed, steps: [], content: "", isStreaming: true)
                == [.activity(ReplyActivity(reasoning: closed, isLive: true))])
        #expect(ReplyParts.make(reasoning: open, steps: [], content: "", isStreaming: false) == [.activity(ReplyActivity(reasoning: open))],
                "a stopped reply is not still thinking")
    }
}

struct ReplyActivityTests {
    private let running = ToolStep(call: ToolCall(id: "1", name: "web_search", argumentsJSON: "{}"), result: nil)
    private var done: ToolStep {
        ToolStep(call: running.call, result: ToolResult(callID: "1", name: "web_search", text: "fine", isError: false))
    }
    private let open = ReasoningTrace(text: "first\nsecond", durationMs: nil)
    private let closed = ReasoningTrace(text: "hm", durationMs: 12_000)

    private func heading(_ activity: ReplyActivity) -> String { activity.heading(ToolChain(steps: activity.steps)) }

    @Test func aFinishedReplySaysWhatItDidAndHowLongItTook() {
        #expect(heading(ReplyActivity(reasoning: closed, steps: [done])) == "Searched the web · 12s")
        #expect(heading(ReplyActivity(reasoning: closed, steps: [done], toolMs: 3_000)) == "Searched the web · 15s")
        #expect(heading(ReplyActivity(steps: [done], toolMs: 3_000)) == "Searched the web · 3s")
        #expect(heading(ReplyActivity(reasoning: closed)) == "Thought for 12s")
        #expect(heading(ReplyActivity(steps: [done])) == "Searched the web")
    }

    @Test func whatHappensNowWinsOverWhatIsOver() {
        let calling = ReplyActivity(reasoning: open, isThinking: true, steps: [running])
        #expect(heading(calling) == ToolChain(steps: [running]).heading, "the call that runs, not the thought")
        #expect(heading(ReplyActivity(reasoning: open, isThinking: true, steps: [done])) == "Thinking…")
        #expect(heading(ReplyActivity(steps: [done], isLive: true)) == "Thinking…", "the model reads what the call brought back")
        #expect(!ReplyActivity(isLive: true).isGenerating, "with no call, only a thought that is coming in says so")
    }

    @Test func aReplyIsLiveUntilItsAnswerStarts() {
        let steps = [done]
        let waiting = ReplyParts.make(reasoning: nil, steps: steps, content: "", isStreaming: true)
        #expect(waiting == [.activity(ReplyActivity(steps: steps, isLive: true))])
        let writing = ReplyParts.make(reasoning: nil, steps: steps, content: "So", isStreaming: true, toolMs: 2_000)
        #expect(writing.first == .activity(ReplyActivity(steps: steps, toolMs: 2_000)))
    }

    @Test func theSymbolSaysWhetherToolsWereUsed() {
        #expect(ReplyActivity(reasoning: closed).symbol != ReplyActivity(steps: [done]).symbol)
    }
}

struct ReplyPartsAttachmentTests {
    private func attachment(_ kind: ChatAttachment.Kind, _ name: String) -> ChatAttachment {
        ChatAttachment(id: UUID(), kind: kind, filename: name, utType: "public.data", byteCount: 10, relativePath: "t/\(name)")
    }

    @Test func filesAndPhotosComeAfterTheAnswerInTheirOwnOrder() {
        let photo = attachment(.image, "a.jpg")
        let doc = attachment(.pdf, "b.pdf")
        let parts = ReplyParts.make(reasoning: nil, steps: [], content: "See these.", isStreaming: false, attachments: [photo, doc])
        #expect(parts == [.text("See these."), .image(photo), .file(doc)])
        #expect(Set(parts.map(\.id)).count == 3, "every part has its own id")
    }

    @Test func aReplyOfOnlyAFileHasOnlyThatPart() {
        let doc = attachment(.text, "notes.txt")
        #expect(ReplyParts.make(reasoning: nil, steps: [], content: "", isStreaming: false, attachments: [doc]) == [.file(doc)])
    }
}

struct ReasoningRecordTests {
    @Test func theReasoningIsKeptWithTheReply() {
        let record = MessageRecord(role: .assistant, content: "x")
        #expect(record.reasoning == nil)
        record.reasoning = ReasoningTrace(text: "thinking", durationMs: 2_000)
        #expect(record.reasoning == ReasoningTrace(text: "thinking", durationMs: 2_000))
        record.reasoning = nil
        #expect(record.reasoningData == nil)
    }

    @Test func unreadableDataReadsAsNoReasoning() {
        let record = MessageRecord(role: .assistant, content: "x")
        record.reasoningData = Data("not json".utf8)
        #expect(record.reasoning == nil)
    }
}

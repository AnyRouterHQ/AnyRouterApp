import Foundation
import Testing
@testable import AnyRouter

struct ChannelLogicTests {
    private func request(
        _ status: ChannelRequestStatus = .working, _ change: (ChannelRequestRecord) -> Void = { _ in }
    ) -> ChannelRequestRecord {
        let request = ChannelRequestRecord(id: "r", channelID: "c", questionID: UUID())
        (request.status, request.hasPlan) = (status, true)
        change(request)
        return request
    }

    private func part(
        _ id: String, _ position: Int, _ state: ChannelTaskState = .planned, model: String? = "m", result: String = ""
    ) -> ChannelTaskRecord {
        let task = ChannelTaskRecord(id: id, requestID: "r", kind: .part, position: position, ownerID: id, modelRef: model)
        (task.state, task.result) = (state, result)
        return task
    }

    private func answer(_ state: ChannelTaskState) -> ChannelTaskRecord {
        let task = ChannelTaskRecord(id: "answer", requestID: "r", kind: .answer, position: 9, ownerID: "lead")
        task.state = state
        return task
    }

    private func next(_ request: ChannelRequestRecord, _ tasks: [ChannelTaskRecord], limit: Double = 0.1) -> ChannelStep? {
        ChannelLogic.next(request, tasks, moneyLimitUSD: limit)
    }

    @Test func aRequestIsPlannedThenDoneInPartsThenAnswered() {
        #expect(next(request(.planning) { $0.hasPlan = false }, []) == .plan)
        #expect(next(request(), [part("a", 0), part("b", 1)]) == .run(taskID: "a"))
        #expect(next(request(), [part("a", 0, .done, result: "A"), part("b", 1)]) == .run(taskID: "b"))
        #expect(next(request(), [part("a", 0, .done, result: "A"), part("b", 1, .failed)]) == .answer)
        #expect(next(request(.answering), [part("a", 0, .done, result: "A"), answer(.planned)]) == .answer)
        #expect(next(request(.answering), [part("a", 0, .done, result: "A"), answer(.done)]) == .finish(nil))
    }

    @Test func aBotAloneAnswersWithoutParts() {
        #expect(next(request(), []) == .answer)
        #expect(next(request(.answering), [answer(.done)]) == .finish(nil))
    }

    @Test func aRequestThatRestsHasNoNextStep() {
        for status in ChannelRequestStatus.allCases {
            let isActive = [.planning, .working, .answering, .waitingApproval].contains(status)
            #expect((next(request(status), [part("a", 0)]) != nil) == isActive, "\(status)")
        }
    }

    @Test func partsOnTheSameModelRunAfterEachOther() {
        let tasks = [part("c", 2, model: "x"), part("a", 0, .done, model: "x", result: "A"), part("b", 1, model: "y")]
        #expect(next(request(), tasks) == .run(taskID: "c"), "its weights are loaded")
        tasks[0].state = .skipped
        #expect(next(request(), tasks) == .run(taskID: "b"))
        #expect(next(request(), [part("a", 0, model: nil), part("b", 1, model: nil)]) == .run(taskID: "a"))
    }

    @Test func whatIsLeftWhenAPartOrTheAnswerFails() {
        #expect(next(request(), [part("a", 0, .failed), part("b", 1, .cancelled)]) == .finish(.noResult))
        let results = [part("a", 0, .done, result: "A")]
        for state in [ChannelTaskState.failed, .skipped, .cancelled] {
            #expect(next(request(.answering), results + [answer(state)]) == .finish(.answerFailed), "\(state)")
        }
        #expect(next(request(.answering), [answer(.failed)]) == .finish(.noResult))
        #expect(next(request(.answering), [answer(.skipped)]) == .finish(.botAway))
    }

    @Test func eachLimitEndsTheRequestWithItsReason() {
        let tasks = [part("a", 0, .done, result: "A"), part("b", 1)]
        #expect(next(request { $0.costUSD = 0.1 }, tasks) == .finish(.moneyLimit))
        #expect(next(request { $0.costUSD = 0.09 }, tasks) == .run(taskID: "b"))
        #expect(next(request(), tasks, limit: 0) == .run(taskID: "b"), "a device model costs nothing, so no limit stops it")
        #expect(next(request { $0.workedSeconds = 600 }, tasks) == .finish(.timeLimit))
        #expect(next(request { $0.steps = 5 }, tasks) == .finish(.stepLimit))
        #expect(next(request { $0.cloudTokens = 60_000 }, tasks) == .answer, "the lead answers with what is there")
        #expect(next(request { $0.cloudTokens = 60_000 }, [part("b", 1)]) == .finish(.noResult))
    }

    @Test func aFinishedAnswerCountsMoreThanALimit() {
        #expect(next(request(.answering) { $0.costUSD = 1 }, [answer(.done)]) == .finish(nil), "it is paid for")
    }

    @Test func workThatWaitsForTheUserGoesOnAlsoAsTheLastStep() {
        let tasks = [part("a", 0), part("b", 1, .waitingApproval)]
        #expect(next(request(.waitingApproval) { $0.steps = 5 }, tasks) == .run(taskID: "b"))
        #expect(next(request(.waitingApproval), [answer(.waitingApproval)]) == .run(taskID: "answer"))
        #expect(next(request(.waitingApproval) { $0.costUSD = 1 }, tasks) == .finish(.moneyLimit))
    }

    // MARK: - Plan

    private func parts(_ answer: String) -> [ChannelPlanLogic.Part]? { ChannelPlanLogic.parts(in: answer, members: 3) }

    @Test func aPlanIsReadLineByLine() {
        #expect(parts("B: find the opening hours\nC: write a post\ndone") == [
            .init(member: 1, instruction: "find the opening hours"), .init(member: 2, instruction: "write a post"),
        ])
        #expect(parts("a: do it: now \n\n Done. ") == [.init(member: 0, instruction: "do it: now")])
        #expect(ChannelPlanLogic.letter(0) == "A" && ChannelPlanLogic.letter(3) == "D")
    }

    @Test func aPlanWithoutPartsMeansThatTheLeadAnswersAlone() {
        #expect(parts("done") == [])
        #expect(parts("I can answer this alone.\ndone") == [])
    }

    @Test func aNameOrAListMarkBesideTheLetterIsFine() {
        for line in [
            "1. B: x", "- B: x", "* **B**: x", "**B:** x", "B (Writer): x", "B “Writer”: x", "B - Writer: x", "[B]: x", "B: **x**",
            "B： x",
        ] {
            #expect(parts(line + "\ndone") == [.init(member: 1, instruction: "x")], "\(line)")
        }
    }

    @Test func otherLinesAreLeftOut() {
        let answer = "Here is the plan:\nNote: B is good at this\nB: tìm giờ mở cửa của bảo tàng\nBe quick: yes\n10: x\ndone"
        #expect(parts(answer) == [.init(member: 1, instruction: "tìm giờ mở cửa của bảo tàng")])
    }

    @Test func aPlanThatCannotBeTrustedIsRefused() {
        #expect(parts("B: find the hours") == nil, "its end is missing")
        #expect(parts("") == nil)
        #expect(parts("D: x\ndone") == nil, "nobody has this letter")
        #expect(parts("B: \ndone") == nil)
        #expect(parts("A: 1\nB: 2\nC: 3\nA: 4\ndone") == nil, "more parts than allowed")
        #expect(parts("A: 1\nB: 2\nC: 3\ndone")?.count == 3)
    }

    @Test func aLongInstructionIsClipped() {
        let long = String(repeating: "x", count: 500)
        #expect(parts("B: \(long)\ndone")?.first?.instruction.count == ChannelLimits.instructionLength)
    }
}

import Foundation
import Testing
@testable import AnyRouter

struct ChannelMentionLogicTests {
    private let bots = [
        ChannelMentionLogic.Bot(id: "a", name: "Trip"), .init(id: "b", name: "Trip planner"), .init(id: "c", name: "Bếp"),
    ]

    @Test func aNameThatIsTypedOutChoosesItsBot() {
        let planner = ChannelMentionLogic.typed(in: " @trip Planner, find a train", bots: bots)
        #expect(planner?.id == "b" && planner?.text == "find a train", "the longest name goes first")
        #expect(ChannelMentionLogic.typed(in: "@Trip: when?", bots: bots)?.id == "a")
        #expect(ChannelMentionLogic.typed(in: "@bep nấu gì?", bots: bots)?.id == "c", "typed without its marks")
        #expect(ChannelMentionLogic.typed(in: "@Trip", bots: bots)?.text == "")
    }

    @Test func ofTwoNamesThatDifferInAMarkTheOneThatWasTypedIsChosen() {
        let twins = [ChannelMentionLogic.Bot(id: "plain", name: "Bep"), .init(id: "marked", name: "Bếp")]
        for bots in [twins, twins.reversed()] {
            #expect(ChannelMentionLogic.typed(in: "@Bếp hi", bots: bots)?.id == "marked")
            #expect(ChannelMentionLogic.typed(in: "@Bep hi", bots: bots)?.id == "plain")
        }
    }

    @Test func anythingElseGoesToTheLead() {
        #expect(ChannelMentionLogic.typed(in: "@Trips are fun", bots: bots) == nil, "the name goes on")
        #expect(ChannelMentionLogic.typed(in: "Ask @Trip", bots: bots) == nil)
        #expect(ChannelMentionLogic.typed(in: "@Nobody hi", bots: bots) == nil)
    }
}

struct ChannelListLogicTests {
    private func line(_ request: ChannelRequestStatus?) -> String {
        ChannelListLogic.line(.init(request: request, worker: "Scout", lastText: "At 9", lastAuthor: "Quill"))
    }

    @Test func theRowSaysWhatGoesOnFirst() {
        #expect(line(.waitingApproval) == "Scout needs your answer")
        #expect(line(.planning) == "Scout is making a plan")
        for status in [ChannelRequestStatus.queued, .working, .answering] { #expect(line(status) == "Scout is working") }
        #expect(line(.interrupted) == "Stopped when the app closed")
        for status in [ChannelRequestStatus.done, .failed, .cancelled, nil] { #expect(line(status) == "Quill: At 9") }
        #expect(ChannelListLogic.line(.init(isPaused: true, request: .working)) == "Paused")
    }

    @Test func aQuietChannelShowsItsLastMessageOrItsTopic() {
        #expect(ChannelListLogic.line(.init(lastText: "When?")) == "You: When?")
        #expect(ChannelListLogic.line(.init(topic: "Lisbon", bots: 2)) == "Lisbon")
        #expect(ChannelListLogic.line(.init(bots: 3)) == "3 bots")
    }

    @Test func aChannelIsSortedAsABotIs() {
        #expect(ChannelListLogic.status(.init(isPaused: true, request: .waitingApproval)) == .paused)
        #expect(ChannelListLogic.status(.init(request: .waitingApproval)) == .waiting)
        for status in [ChannelRequestStatus.queued, .planning, .working, .answering] {
            #expect(ChannelListLogic.status(.init(request: status)) == .running)
        }
        for status in [ChannelRequestStatus.interrupted, .done, .failed, .cancelled, nil] {
            #expect(ChannelListLogic.status(.init(request: status)) == .idle)
        }
    }
}

struct ChannelFormLogicTests {
    @Test func aValueThatIsSetIsAlwaysAChoice() {
        #expect(ChannelFormLogic.choices([1, 2], with: 2) == [1, 2])
        #expect(ChannelFormLogic.choices([1, 5], with: 3) == [1, 3, 5])
    }

    @Test func theNameComesFromTheTopic() {
        #expect(ChannelFormLogic.name(for: "\n Our trip to Lisbon\nin May") == "Our trip to Lisbon")
        #expect(ChannelFormLogic.name(for: " \n") == "")
    }

    @Test func upToFourBotsArePutInAndTheLeadIsAlwaysOneOfThem() {
        var draft = ChannelDraft()
        draft.name = "Trip"
        let order = ["a", "b", "c", "d", "e"], now = Date(timeIntervalSince1970: 100)
        ChannelFormLogic.toggle("b", in: &draft, order: order, now: now)
        #expect(draft.leadID == "b" && draft.members["b"]?.since == now)
        #expect(!ChannelFormLogic.canSave(draft), "one bot is not a channel")
        ChannelFormLogic.toggle("a", in: &draft, order: order, now: now)
        #expect(draft.leadID == "b" && ChannelFormLogic.canSave(draft), "who comes later does not take the lead")
        ChannelFormLogic.toggle("b", in: &draft, order: order, now: now)
        #expect(draft.leadID == "a" && Set(draft.members.keys) == ["a"], "the lead left, so the next one leads")
        for id in ["b", "c", "d", "e"] { ChannelFormLogic.toggle(id, in: &draft, order: order, now: now) }
        #expect(Set(draft.members.keys) == ["a", "b", "c", "d"] && !ChannelFormLogic.hasRoom(draft), "there is no room for a fifth")
    }

    @Test func theCloudNoteNamesEveryBotThatSendsMessagesAway() {
        #expect(ChannelFormLogic.cloudNote([]) == nil)
        #expect(ChannelFormLogic.cloudNote(["Quill"])?.hasPrefix("Quill works in the cloud.") == true)
        let both = ChannelFormLogic.cloudNote(["Quill", "Scout"])
        #expect(both?.contains("Quill") == true && both?.contains("Scout") == true && both?.contains("their models") == true)
    }

    @Test func anEmptyChannelSaysHowItWorks() {
        #expect(ChannelFormLogic.hello(lead: "Trip", others: ["Scout"]) == "Trip leads. It asks Scout for help and gives you one answer.")
        #expect(ChannelFormLogic.hello(lead: "Trip", others: []) == "Trip leads.")
    }

    @Test func aChannelKeepsTwoBotsAndItsLead() {
        #expect(ChannelFormLogic.whyStays(isLead: false, members: 3) == nil)
        #expect(ChannelFormLogic.whyStays(isLead: true, members: 3)?.contains("leads") == true)
        #expect(ChannelFormLogic.whyStays(isLead: false, members: 2)?.contains("two bots") == true)
    }
}

struct ChannelNoticeTests {
    private let trip = ChannelMentionLogic.Bot(id: "a", name: "Trip")
    private let quill = ChannelMentionLogic.Bot(id: "b", name: "Quill")

    @Test func whatStopsTheChannelComesBeforeWhatStopsOneBot() {
        func make(_ members: [ChannelMentionLogic.Bot], lead: String = "a", isPaused: Bool = false) -> ChannelNotice? {
            ChannelNotice.make(isPaused: isPaused, leadID: lead, members: members, unagreed: members.filter { $0.id == "b" })
        }
        #expect(make([], isPaused: true) == .tooFew(left: nil))
        #expect(make([quill], isPaused: true) == .tooFew(left: "Quill"))
        #expect(make([trip, quill], lead: "gone", isPaused: true) == .leadGone, "a new lead is what it needs, not Resume")
        #expect(make([trip, quill], isPaused: true) == .paused)
        #expect(make([trip, quill]) == .needsAgreement(id: "b", name: "Quill"))
        #expect(make([trip, .init(id: "c", name: "Scout")]) == nil)
    }

    @Test func onlyAMissingAgreementLetsTheOthersWork() {
        let blocking: [ChannelNotice] = [.tooFew(left: nil), .tooFew(left: "Quill"), .leadGone, .paused]
        for notice in blocking { #expect(notice.blocks && !notice.text.isEmpty) }
        let agreement = ChannelNotice.needsAgreement(id: "b", name: "Quill")
        #expect(!agreement.blocks && agreement.text.hasPrefix("Quill works in the cloud"))
        #expect(ChannelNotice.tooFew(left: "Quill").text.contains("Only Quill is left"))
    }
}

struct ChannelPlanCardLogicTests {
    private func request(_ status: ChannelRequestStatus, _ failure: ChannelFailure? = nil, to addressee: String? = nil) -> ChannelRequestRecord {
        let request = ChannelRequestRecord(id: "r", channelID: "c", questionID: UUID(), addresseeID: addressee)
        (request.status, request.failure) = (status, failure)
        return request
    }

    private func task(
        _ id: String, _ owner: String, _ state: ChannelTaskState = .planned, kind: ChannelTaskKind = .part, askedBy: String? = "lead",
        _ what: String = "Find trains", result: String = "", run: String? = nil
    ) -> ChannelTaskRecord {
        let task = ChannelTaskRecord(
            id: id, requestID: "r", kind: kind, position: 0, ownerID: owner, askedByID: askedBy, instruction: kind == .part ? what : "")
        (task.state, task.result, task.runID) = (state, result, run)
        return task
    }

    private func logic(
        _ request: ChannelRequestRecord, _ tasks: [ChannelTaskRecord] = [], isPaused: Bool = false,
        reason: @escaping (ChannelTaskRecord) -> String? = { _ in nil }
    ) -> ChannelPlanCardLogic {
        ChannelPlanCardLogic(request: request, tasks: tasks, leadID: "lead", isPaused: isPaused, name: { $0.capitalized }, reason: reason)
    }

    // MARK: - Card

    @Test func theCardSaysHowFarARequestIs() {
        #expect(logic(request(.queued)).card.title == "Next")
        let planning = logic(request(.planning)).card
        #expect(planning.title == "Lead is making a plan" && planning.isBusy)
        #expect(logic(request(.working)).card.title == "Working", "one bot alone has no plan")
        let tasks = [task("1", "scout", .done, run: "x"), task("2", "quill", .running, run: "y")]
        let working = logic(request(.working), tasks).card
        #expect(working.title == "Plan" && working.detail == "Step 2 of 3" && working.isBusy)
        #expect(working.rows.map(\.mark) == [.done, .working, .waiting], "the answer is the last step")
        #expect(working.rows.map(\.state) == ["Scout · Done", "Quill is working", "Lead · Next"])
        #expect(working.rows.map(\.taskID) == ["1", "2", nil], "work that has not begun has no page")
        let answer = task("3", "lead", .running, kind: .answer, askedBy: nil, run: "z")
        let answering = logic(request(.answering), [task("1", "scout", .done), answer]).card
        #expect(answering.detail == "Step 2 of 2" && answering.rows.last?.state == "Lead is writing")
        #expect(answering.rows.last?.what == "Write the answer")
    }

    @Test func aCardThatIsUpIsNamed() {
        let card = logic(request(.waitingApproval), [task("1", "scout", .waitingApproval)]).card
        #expect(card.title == "Waits for you" && card.detail == "Scout needs your answer." && !card.isBusy)
        #expect(card.rows.first?.mark == .needsYou && card.rows.first?.state == "Scout needs your answer")
        #expect(logic(request(.waitingApproval)).card.detail == nil)
    }

    @Test func workThatEndedWithTheAppCanGoOn() {
        let card = logic(request(.interrupted), [task("1", "scout", .done), task("2", "quill")]).card
        #expect(card.canGoOn && !card.isBusy && card.title == "Stopped when the app closed")
        #expect(card.rows.map(\.state) == ["Scout · Done", "Quill · Not started", "Lead · Not started"])
    }

    /// The lead was deleted while the bots worked: nothing moves until there is a new one, so nothing may look as if it did.
    @Test func aPausedChannelShowsNoWork() {
        let card = logic(request(.planning), isPaused: true).card
        #expect(card.title == "Paused" && card.detail != nil && !card.isBusy)
        #expect(logic(request(.working), [task("1", "scout")], isPaused: true).card.rows.first?.state == "Scout · Not started")
        #expect(logic(request(.interrupted), isPaused: true).card.title == "Stopped when the app closed")
        #expect(logic(request(.cancelled), isPaused: true).card.title == "Stopped")
    }

    @Test func theCardSaysWhyThereIsNoAnswer() {
        #expect(logic(request(.cancelled)).card.title == "Stopped")
        #expect(logic(request(.done)).card.title == "Done")
        #expect(logic(request(.failed, .moneyLimit)).card.detail?.contains(ChannelFormLogic.money(0.1)) == true)
        #expect(logic(request(.failed, .timeLimit)).card.detail == "It took more than 10 minutes of work.")
        #expect(logic(request(.failed, .stepLimit)).card.detail == "It took more than 5 steps.")
        for failure in [ChannelFailure.noResult, .answerFailed, nil] {
            #expect(logic(request(.failed, failure)).card.detail == "None of the bots got a result.")
        }
        let named = request(.failed, .botAway, to: "scout")
        #expect(logic(named).card.detail == nil)
        named.away = ["scout": .paused]
        #expect(logic(named).card.detail == "Scout is paused.")
    }

    // MARK: - Steps

    @Test func eachStepSaysHowItEnded() {
        let failed = task("1", "scout", .failed, run: "x")
        #expect(logic(request(.failed), [failed], reason: { _ in "no credit left" }).card.rows.first?.state == "Scout stopped: no credit left")
        #expect(logic(request(.failed), [failed]).card.rows.first?.state == "Scout stopped: something went wrong")
        let states = logic(
            request(.cancelled), [task("1", "scout", .cancelled, run: "x"), task("2", "quill", .cancelled), task("3", "away", .skipped)]
        ).card.rows.map(\.state)
        #expect(states == ["Scout · Stopped", "Quill · Not started", "Away · Left out"])
        #expect(logic(request(.working), [task("1", "scout", askedBy: nil, "")]).card.rows.first?.what == "Answer your message")
    }

    @Test func aBotThatHangsIsNotBlamedOnTheSystem() {
        #expect(ChannelPlanCardLogic.reason(.outOfTime) == "it took more than 4 minutes")
        #expect(ChannelPlanCardLogic.reason(.noCredit) == AgentRunTextLogic.shortReason(.noCredit))
    }

    @Test func aBotThatWasLeftOutIsListedOnce() {
        let request = request(.working)
        request.away = ["quill": .paused, "scout": .offline, "ada": .deleted]
        let rows = logic(request, [task("1", "scout", .skipped)]).card.rows
        #expect(rows.map(\.state) == ["Scout needs the internet", "Lead · Next", "Ada was deleted", "Quill is paused"])
        #expect(rows.last?.what == "Left out" && rows.last?.mark == .leftOut)
    }

    @Test func everyReasonAndMarkHasItsOwnWordsAndSymbol() {
        let words = ChannelAbsence.allCases.map { ChannelPlanCardLogic.absence($0, of: "Scout") }
        #expect(Set(words).count == words.count && words.allSatisfy { $0.contains("Scout") })
        let symbols = ChannelPlanCard.Mark.allCases.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
    }

    // MARK: - Under the answer

    @Test func theWorkIsFoldedIntoOneLine() {
        let done = request(.done)
        let scout = task("1", "scout", .done, result: "At 9"), quill = task("2", "quill", .done, result: "Join us")
        #expect(logic(done).summary == nil, "one bot did everything")
        #expect(logic(done, [scout]).summary == "Scout helped" && logic(done, [scout]).helpers == ["scout"])
        #expect(logic(done, [scout, quill, scout]).summary == "2 bots helped", "a bot counts once")
        let own = task("3", "lead", .done, result: "Mine")
        #expect(logic(done, [own]).summary == "How it was made")
        done.away = ["quill": .paused]
        #expect(logic(done).summary == "Quill was left out")
        done.away = ["quill": .paused, "scout": .offline]
        #expect(logic(done).summary == "2 bots were left out")
    }

    @Test func anAnswerThatIsNotWhatWasPlannedSaysSo() {
        let part = task("1", "scout", .done, result: "At 9")
        #expect(logic(request(.done), [part]).note == nil && logic(request(.done)).note == nil)
        #expect(logic(request(.failed, .answerFailed), [part]).note?.hasPrefix("Lead could not write one answer.") == true)
        #expect(logic(request(.failed, .moneyLimit), [part]).note?.contains("your limit") == true)
        for failure in [ChannelFailure.timeLimit, .stepLimit] {
            #expect(logic(request(.failed, failure), [part]).note?.hasPrefix("Stopped at a limit.") == true)
        }
        let everyone = task("1", "scout", .done, askedBy: nil, "", result: "At 9")
        #expect(logic(request(.done), [everyone]).note == "Lead could not make a plan, so everyone answered.")
    }

    @Test func theCostIsOnlyCalledNothingWhenNoCloudModelWorked() {
        let request = request(.done)
        request.workedSeconds = 48
        #expect(logic(request).cost.hasSuffix("It cost nothing."))
        request.cloudTokens = 10
        #expect(logic(request).cost.hasSuffix("of work."), "the price is not known")
        request.costUSD = 0.03
        #expect(logic(request).cost.contains(ChannelFormLogic.money(0.03)))
    }
}

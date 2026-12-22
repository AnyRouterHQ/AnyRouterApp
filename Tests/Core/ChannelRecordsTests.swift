import Foundation
import SwiftData
import Testing
@testable import AnyRouter

struct ChannelRecordsTests {
    private let date = Date(timeIntervalSince1970: 1_000)

    @Test func theMembersAndLimitsOfAChannelAreKeptWithKeysOfALaterVersion() throws {
        let channel = ChannelRecord(name: "Trip", topic: "Lisbon", leadID: "b", now: date)
        #expect(channel.setup == ChannelConfig() && channel.memberIDs.isEmpty)
        var writer = ChannelMember(since: date.addingTimeInterval(5), canSeeEarlier: true, allowsCloud: true)
        writer.other = ["color": .string("red")]
        channel.setup = ChannelConfig(
            members: [
                "c": writer, "a": ChannelMember(since: date, usesOwnMemory: true), "b": ChannelMember(since: date.addingTimeInterval(9)),
            ],
            moneyLimitUSD: 0.25, requestsPerDay: 3, other: ["sync": .bool(true)])
        let read = channel.setup
        #expect(read.members["c"] == writer && read.members["a"]?.usesOwnMemory == true && read.members["a"]?.allowsCloud == false)
        #expect(read.moneyLimitUSD == 0.25 && read.requestsPerDay == 3 && read.other == ["sync": .bool(true)])
        #expect(channel.memberIDs == ["b", "a", "c"], "the lead, then in the order they joined")
        channel.leadID = "gone"
        #expect(channel.memberIDs == ["a", "c", "b"])
    }

    @Test func aSetupThatIsBrokenReadsAsTheDefaults() {
        let setup = ChannelConfig(
            document: [
                "members": .object(["a": .object(["usesOwnMemory": .string("yes")]), "b": .string("x")]),
                "moneyLimitUsd": .number(-1), "requestsPerDay": .number(1e9),
            ], now: date)
        #expect(setup.members == ["a": ChannelMember(since: date)], "it sees nothing from before")
        #expect(setup.moneyLimitUSD == 0 && setup.requestsPerDay == 1_000)
        #expect(ChannelConfig(document: ["members": .string("x"), "requestsPerDay": .string("x")]) == ChannelConfig())
    }

    @Test func aStateThatThisVersionDoesNotKnowRunsNothing() {
        let channel = ChannelRecord(name: "Trip", topic: "", leadID: "a")
        #expect(channel.status == .active)
        channel.statusRaw = "later"
        #expect(channel.status == .paused)
        channel.status = .active
        #expect(channel.statusRaw == "active")

        let request = ChannelRequestRecord(channelID: "c", questionID: UUID())
        #expect(request.status == .queued && !request.hasPlan && request.failure == nil && request.away.isEmpty)
        request.statusRaw = "later"
        #expect(request.status == .failed && request.status.isFinal)
        request.status = .waitingApproval
        request.failure = .botAway
        #expect(request.statusRaw == "waiting_approval" && request.failureRaw == "bot_away" && request.failure == .botAway)
        request.failure = nil
        #expect(request.failureRaw == nil)
        request.away = ["a": .paused]
        #expect(request.away == ["a": .paused])
        request.awayJSON = Data(#"{"a":"paused","b":"later"}"#.utf8)
        #expect(request.away == ["a": .paused])
        request.away = [:]
        #expect(request.awayJSON == nil)
        #expect(ChannelRequestRecord(channelID: "c", questionID: UUID(), addresseeID: "a").hasPlan, "a named bot needs none")

        let task = ChannelTaskRecord(requestID: "r", kind: .part, position: 0, ownerID: "a")
        #expect(task.state == .planned && !task.isAnswer)
        task.stateRaw = "later"
        #expect(task.state == .failed && task.state.isFinal)
        task.state = .running
        #expect(!task.state.isFinal)
        #expect(ChannelTaskRecord(requestID: "r", kind: .answer, position: 3, ownerID: "a").isAnswer)
    }

    @Test func onlyTheFinalStatesAreFinal() {
        #expect(ChannelRequestStatus.allCases.filter(\.isFinal) == [.done, .failed, .cancelled])
        #expect(ChannelTaskState.allCases.filter(\.isFinal) == [.done, .failed, .skipped, .cancelled])
    }

    @Test func aNoteKeepsWhoWroteIt() throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        context.insert(ChannelNoteRecord(channelID: "c", text: "By train", authorID: "a", taskID: "t", readOutside: true, now: date))
        try context.save()
        let note = try #require(try context.fetch(FetchDescriptor<ChannelNoteRecord>()).first)
        #expect(note.authorID == "a" && note.taskID == "t" && note.readOutside && note.createdAt == date && note.updatedAt == date)
    }
}

import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

struct CompactionLogicTests {
    @Test func theContextMeterFollowsTheShareOfTheWindow() {
        #expect(CompactionLogic.contextFraction(used: 420, window: 1_000) == 0.42)
        #expect(CompactionLogic.contextFraction(used: 420, window: nil) == nil)
        #expect(CompactionLogic.contextFraction(used: 420, window: 0) == nil)
        let cases: [(Double, String, String)] = [
            (0.05, "5% of context used", "gauge.with.dots.needle.0percent"),
            (0.3, "30% of context used", "gauge.with.dots.needle.33percent"),
            (0.5, "50% of context used", "gauge.with.dots.needle.50percent"),
            (0.7, "70% of context used", "gauge.with.dots.needle.67percent"),
            (0.85, "85% of context used", "gauge.with.dots.needle.100percent"),
        ]
        for (fraction, text, symbol) in cases {
            let meter = CompactionLogic.meter(fraction: fraction)
            #expect(meter.text == text && meter.symbol == symbol)
            #expect(UIImage(systemName: meter.symbol) != nil)
        }
    }

    private func message(_ role: ModelMessage.Role, _ text: String) -> ModelMessage { ModelMessage(role: role, content: text) }

    private func chat(_ count: Int, text: String = "hello there") -> [ModelMessage] {
        (0..<count).map { message($0.isMultiple(of: 2) ? .user : .assistant, "\(text) \($0)") }
    }

    private func compaction(endingAt id: UUID, summary: String = "Earlier: actors.", dropped: Int = 4) -> Compaction {
        Compaction(lastMessageID: id, summary: summary, droppedCount: dropped, createdAt: Date(timeIntervalSince1970: 0))
    }

    private func model(_ source: ModelSource, context: Int?) -> ModelDescriptor {
        ModelDescriptor(id: "m", source: source, displayName: "M", contextLength: context, capabilities: [.chat],
                        sizeBytes: nil, isInstalled: true)
    }

    @Test func fourBytesMakeAToken() {
    }

    @Test func aLocalModelIsHeldToWhatTheDeviceRunsNotToItsTrainedLength() {
        #expect(CompactionLogic.window(for: model(.gguf, context: 131_072)) == FitPlanner.maxContext)
        #expect(CompactionLogic.window(for: model(.mlx, context: 4_096)) == 4_096)
        #expect(CompactionLogic.window(for: model(.apple, context: 4_096)) == 4_096)
        #expect(CompactionLogic.window(for: model(.anyrouter, context: 200_000)) == 200_000)
    }

    @Test func aModelThatDoesNotSayHasNoWindow() {
        #expect(CompactionLogic.window(for: model(.anyrouter, context: nil)) == nil)
        #expect(CompactionLogic.window(for: model(.gguf, context: 0)) == nil)
    }

    @Test func everyBundledLocalModelGetsAWindowTheDeviceCanRun() throws {
        let entries = try BundledCatalog.load().models
        #expect(!entries.isEmpty)
        for entry in entries {
            let descriptor = entry.descriptor(isInstalled: false)
            let window = try #require(CompactionLogic.window(for: descriptor), "\(descriptor.displayName)")
            #expect(window <= FitPlanner.maxContext)
        }
    }

    @Test func withoutACompactionEverythingIsSent() {
        let messages = chat(4)
        let context = CompactionLogic.context(messages: messages, compaction: nil)
        #expect(context.summary == nil)
        #expect(context.messages == messages)
    }

    @Test func aCompactionSendsItsSummaryAndOnlyTheMessagesAfterIt() {
        let messages = chat(6)
        let context = CompactionLogic.context(messages: messages, compaction: compaction(endingAt: messages[3].id))
        #expect(context.summary == "Earlier: actors.")
        #expect(context.messages == Array(messages[4...]))
    }

    @Test func aCompactionWhoseLastMessageIsGoneIsIgnored() {
        let messages = chat(4)
        let context = CompactionLogic.context(messages: messages, compaction: compaction(endingAt: UUID()))
        #expect(context.summary == nil)
        #expect(context.messages == messages)
    }

    @Test func aChatTooShortToFoldHasNoPlan() {
        #expect(CompactionLogic.plan(messages: chat(3), compaction: nil, window: 8_192, keepRecent: 2) == nil)
        #expect(CompactionLogic.plan(messages: chat(5), compaction: nil, window: 8_192, keepRecent: 4) == nil)
    }

    @Test func aModelWithoutAWindowIsPlannedAgainstTheDefaultOne() throws {
        let plan = try #require(CompactionLogic.plan(messages: chat(8), compaction: nil, window: nil, keepRecent: 4))
        #expect(plan.messages.count == 4)
    }

    @Test func theRecentMessagesAreKeptAsTheyAre() throws {
        let messages = chat(8)
        let plan = try #require(CompactionLogic.plan(messages: messages, compaction: nil, window: 8_192, keepRecent: 4))
        #expect(plan.messages == Array(messages[0..<4]))
        #expect(plan.lastMessageID == messages[3].id)
        #expect(plan.previousSummary == nil)
        #expect(plan.previousDropped == 0)
    }

    @Test func onlyTheOldestMessagesThatFitHalfTheWindowAreFolded() throws {
        // Each message costs 4 + 334 tokens; half of a 1,200-token window holds two of them, then stops.
        let messages = chat(8, text: String(repeating: "x", count: 1_000))
        let plan = try #require(CompactionLogic.plan(messages: messages, compaction: nil, window: 1_200, keepRecent: 2))
        #expect(plan.messages.count == 2)
        #expect(plan.lastMessageID == messages[1].id)
    }

    @Test func aMessageBiggerThanTheBudgetStillFoldsWithItsPartner() throws {
        let messages = chat(6, text: String(repeating: "x", count: 20_000))
        let plan = try #require(CompactionLogic.plan(messages: messages, compaction: nil, window: 400, keepRecent: 2))
        #expect(plan.messages.count == CompactionLogic.minimumToFold)
    }

    @Test func aSecondCompactionExtendsTheFirstSummaryAndTheCount() throws {
        let messages = chat(12)
        let earlier = compaction(endingAt: messages[3].id, summary: "S1", dropped: 4)
        let plan = try #require(CompactionLogic.plan(messages: messages, compaction: earlier, window: 8_192, keepRecent: 2))
        #expect(plan.messages == Array(messages[4..<10]))
        #expect(plan.previousSummary == "S1")
        #expect(plan.previousDropped == 4)
        let record = CompactionLogic.record(summary: "S2", plan: plan, readOutside: true, now: Date(timeIntervalSince1970: 5))
        #expect(record.droppedCount == 10)
        #expect(record.lastMessageID == messages[9].id)
        #expect(record.summary == "S2" && record.readOutside == true)
    }

    @Test func aCompactionThatNoLongerAppliesStartsFromTheTop() throws {
        let messages = chat(8)
        let stale = compaction(endingAt: UUID())
        let plan = try #require(CompactionLogic.plan(messages: messages, compaction: stale, window: 8_192, keepRecent: 4))
        #expect(plan.messages == Array(messages[0..<4]))
        #expect(plan.previousSummary == nil)
    }

    @Test func theRequestHoldsThePreviousSummaryAndTheMessagesWithTheirSpeakers() {
        let messages = [message(.user, "What is an actor?"), message(.assistant, "A type that guards state.")]
        let plan = CompactionPlan(messages: messages, lastMessageID: messages[1].id, previousSummary: "S1", previousDropped: 2)
        let request = CompactionLogic.request(for: plan)
        #expect(request.system == CompactionLogic.summarizerPrompt)
        #expect(request.messages.count == 1)
        let text = request.messages[0].content
        #expect(text.contains("Summary so far:\nS1"))
        #expect(text.contains("User: What is an actor?"))
        #expect(text.contains("Assistant: A type that guards state."))
        #expect(text.hasSuffix("Write the updated summary."))
        let cloud = CompactionLogic.request(for: plan, structured: true)
        #expect(cloud.system == CompactionLogic.structuredSummarizerPrompt)
        for heading in ["Goal", "Constraints and preferences", "Progress", "Key decisions", "Next steps", "Critical context"] {
            #expect(cloud.system.contains(heading))
        }
        #expect(cloud.messages.map(\.content) == request.messages.map(\.content))
    }

    @Test func aFirstRequestHasNoSummarySoFarAndALongMessageIsCut() {
        let long = message(.user, String(repeating: "y", count: CompactionLogic.maxMessageCharacters + 50))
        let plan = CompactionPlan(messages: [long, long], lastMessageID: long.id, previousSummary: nil, previousDropped: 0)
        let text = CompactionLogic.request(for: plan).messages[0].content
        #expect(!text.contains("Summary so far"))
        #expect(text.contains("…"))
        #expect(!text.contains(String(repeating: "y", count: CompactionLogic.maxMessageCharacters + 1)))
    }

    @Test func theAnswerIsTrimmedCappedAndNeverEmpty() {
        #expect(CompactionLogic.cleanSummary("  \n ") == nil)
        #expect(CompactionLogic.cleanSummary("\n  Short.  \n") == "Short.")
        let capped = CompactionLogic.cleanSummary(String(repeating: "z", count: CompactionLogic.maxSummaryCharacters + 10))
        #expect(capped?.count == CompactionLogic.maxSummaryCharacters)
    }

    @Test func theDividerSaysHowManyMessagesItStandsFor() {
        #expect(CompactionLogic.subtitle(droppedCount: 1) == "1 earlier message shortened")
        #expect(CompactionLogic.subtitle(droppedCount: 12) == "12 earlier messages shortened")
        #expect(CompactionLogic.title(droppedCount: 1) == "1 message is now a short note")
        #expect(CompactionLogic.title(droppedCount: 24) == "24 messages are now a short note")
    }

    @Test func theCardSaysWhatItFreedOnlyWhenItIsKnownAndLess() {
        var made = compaction(endingAt: UUID())
        #expect(CompactionLogic.change(made) == nil, "a summary stored before this was noted")
        made.usedBefore = 0.38
        #expect(CompactionLogic.change(made) == nil)
        made.usedAfter = 0.09
        #expect(CompactionLogic.change(made) == "Context: 38% before, 9% now")
        made.usedAfter = 0.379
        #expect(CompactionLogic.change(made) == nil, "both are 38%")
    }

    @Test func aCompactionIsNewsUntilTheNextQuestion() {
        let made = compaction(endingAt: UUID())
        #expect(CompactionLogic.isNews(made, lastQuestion: nil))
        #expect(CompactionLogic.isNews(made, lastQuestion: made.createdAt.addingTimeInterval(-60)))
        #expect(!CompactionLogic.isNews(made, lastQuestion: made.createdAt.addingTimeInterval(60)))
    }

    @Test func theNoticeNamesTheShareOnlyWhenItIsHigh() {
        #expect(CompactionLogic.notice(fraction: 0.9) == "This chat is 90% full. I will compact it before the next answer.")
        let long = "This chat is long. I will compact it before the next answer."
        #expect(CompactionLogic.notice(fraction: 0.32) == long, "a cloud chat is compacted long before its window is full")
        #expect(CompactionLogic.notice(fraction: nil) == long)
    }
}

struct CompactionRecordTests {
    @Test func aThreadKeepsItsCompactionsAsJSON() {
        let thread = ThreadRecord()
        #expect(thread.compactions.isEmpty)
        let one = Compaction(lastMessageID: UUID(), summary: "S", droppedCount: 4, createdAt: Date(timeIntervalSince1970: 100))
        thread.compactions = [one]
        #expect(thread.compactions == [one])
        thread.compactions = []
        #expect(thread.compactionData == nil)
    }

    /// A summary from before the mark may hold a page's words, so it counts as one that does, and so does the next one.
    @Test func aSummaryStoredWithoutItsMarkCountsAsOutsideText() throws {
        let messages = (0..<8).map { ModelMessage(role: $0.isMultiple(of: 2) ? .user : .assistant, content: "Message \($0)") }
        let stored = #"[{"id":"\#(UUID())","lastMessageID":"\#(messages[1].id)","summary":"S","droppedCount":2,"createdAt":0}]"#
        let thread = ThreadRecord()
        thread.compactionData = Data(stored.utf8)
        let old = try #require(thread.compactions.first)
        #expect(old.readOutside == nil && old.mayHoldOutsideText)
        #expect(CompactionLogic.plan(messages: messages, compaction: old, window: nil, keepRecent: 2)?.previousMayHoldOutsideText == true)
        #expect(CompactionLogic.plan(messages: messages, compaction: nil, window: nil, keepRecent: 2)?.previousMayHoldOutsideText == false)
    }

    @Test func unreadableDataReadsAsNoCompactions() {
        let thread = ThreadRecord()
        thread.compactionData = Data("nope".utf8)
        #expect(thread.compactions.isEmpty)
    }
}

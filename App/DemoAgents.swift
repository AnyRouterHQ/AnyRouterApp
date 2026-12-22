import Foundation
import SwiftData

extension DemoData {
    /// Four agents in the states the Bots screens draw: working on schedule, waiting for an approval, paused, and one
    /// whose last run failed. They have no chats, so the chat list of the demo stays as it is.
    @MainActor
    static func insertAgents(in context: ModelContext, at now: Date) {
        let zone = TimeZone.current.identifier

        let news = demoAgent("news", "Morning news", "a1.block.violet.tall.newspaper", "Tell me what changed in AI policy since yesterday.", now)
        // The one agent that is saved, so turning saving off asks what happens to its copy.
        news.setup.sync = true
        news.accountID = AgentOwner.unclaimed
        news.base = news.makeDTO()
        context.insert(news)
        context.insert(AgentScheduleRecord(
            id: "demo-schedule-news", agentID: news.id, title: "Every morning", prompt: "Look for new stories and sum them up.",
            rule: .daily(hour: 8, minute: 0), timeZoneID: zone, now: now))
        context.insert(AgentMemoryItem(
            agentID: news.id, scope: .agent, kind: "preference", text: "Skip stories about funding rounds.", source: .user,
            now: now.addingTimeInterval(-7_200)))
        context.insert(AgentMemoryItem(
            agentID: news.id, scope: .user, kind: "preference", text: "Prefers short answers with links.", source: .agent,
            now: now.addingTimeInterval(-3_600)))
        for day in 1...3 {
            let run = AgentInstanceRun(
                agentID: news.id, trigger: .schedule, scheduleID: "demo-schedule-news", modelRef: news.modelRef,
                now: now.addingTimeInterval(-86_400 * Double(day)))
            finishRun(run, .done, after: 42)
            run.summary = "Three new stories: a draft rule in the EU, a court date, and a new safety report."
            run.toolCalls = 4
            context.insert(run)
        }

        let trip = demoAgent("trip", "Trip planner", "a1.sign.blue.tall.airplane", "Plan a week in Lisbon in May under 1,500 euros.", now)
        context.insert(trip)
        let waiting = AgentInstanceRun(agentID: trip.id, trigger: .manual, modelRef: trip.modelRef, now: now.addingTimeInterval(-600))
        waiting.status = .waitingApproval
        waiting.summary = "Wants to set an alarm for the ticket sale."
        context.insert(waiting)

        let reading = demoAgent("reading", "Reading list", "a1.ribbon.green.tall.books.vertical", "Keep my reading list short and in order.", now)
        reading.status = .paused
        context.insert(reading)
        context.insert(AgentScheduleRecord(
            id: "demo-schedule-reading", agentID: reading.id, title: "Weekend", prompt: "Pick one thing to read.",
            rule: .weekly(weekdays: [6, 7], hour: 10, minute: 30), timeZoneID: zone, now: now))

        let prices = demoAgent("prices", "Price watch", "a1.ticket.orange.tall.tag", "Tell me when the camera costs less than 900 euros.", now)
        prices.modelRef = "anyrouter/openai/gpt-5"
        context.insert(prices)
        context.insert(AgentScheduleRecord(
            id: "demo-schedule-prices", agentID: prices.id, title: "Every 6 hours", prompt: "Check the price.",
            rule: .interval(minutes: 360), timeZoneID: zone, now: now))
        let failed = AgentInstanceRun(
            agentID: prices.id, trigger: .schedule, scheduleID: "demo-schedule-prices", modelRef: prices.modelRef,
            now: now.addingTimeInterval(-5_400))
        finishRun(failed, .failed, after: 3)
        failed.failure = .noCredit
        context.insert(failed)
    }

    @MainActor
    private static func demoAgent(_ id: String, _ name: String, _ icon: String, _ goal: String, _ now: Date) -> AgentInstanceRecord {
        let record = AgentInstanceRecord(
            id: "demo-agent-" + id, name: name, icon: icon, modelRef: AppleFoundationEngine.modelID,
            createdAt: now.addingTimeInterval(-86_400 * 5), updatedAt: now)
        var setup = AgentConfig()
        setup.goal = goal
        setup.sync = false
        record.setup = setup
        return record
    }

    private static func finishRun(_ run: AgentInstanceRun, _ status: AgentInstanceRunStatus, after seconds: Double) {
        run.status = status
        run.endedAt = run.startedAt.addingTimeInterval(seconds)
    }
}

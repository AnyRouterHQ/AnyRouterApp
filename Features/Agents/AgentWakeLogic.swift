import Foundation

/// A notification about an agent. The id names the schedule or the agent, so a newer one takes the place of an older one.
struct AgentNote: Equatable, Sendable {
    var id: String
    var agentID: String
    var title: String
    var body: String
    /// Nil shows it at once.
    var date: Date?
    /// It makes no sound and does not light the screen: it only says that something is there to read.
    var isQuiet = false
}

/// What the app leaves with iOS for the time it does not run.
struct AgentWakePlan: Equatable, Sendable {
    /// The next slot of each schedule, soonest first.
    var ready: [AgentNote] = []
    /// Agents that wait for the user's answer.
    var waiting: [AgentNote] = []
    /// Notes that iOS may show already and that still hold: their slot has not run yet.
    var dueIDs: Set<String> = []
    /// The next slot of all.
    var nextSlot: Date?
    /// Nothing that the next background time is for can run without a connection.
    var needsNetwork = false
}

enum AgentWakeLogic {
    /// An agent that may run: active, and not of another account.
    struct Agent: Equatable, Sendable {
        struct Schedule: Equatable, Sendable {
            var id: String
            var timing: AgentScheduleTiming
        }

        var id: String
        var name: String
        var schedules: [Schedule] = []
        var isWaiting = false
        /// Its model for the background is a cloud model.
        var needsNetwork = false
    }

    /// iOS keeps 64 waiting notifications of an app.
    static let notesLimit = 30
    /// How long a slot that is due waits before iOS is asked to wake the app for it again.
    static let retryAfter: TimeInterval = 900

    private static let waitingPrefix = "agent-waiting-"

    static func readyID(_ scheduleID: String) -> String { "agent-ready-" + scheduleID }
    static func waitingID(_ agentID: String) -> String { waitingPrefix + agentID }
    static func doneID(_ agentID: String) -> String { "agent-done-" + agentID }

    /// After a run that nobody watched. One for each bot, and the newer one takes the place of the older one.
    static func doneNote(_ agentID: String, name: String) -> AgentNote {
        AgentNote(id: doneID(agentID), agentID: agentID, title: name, body: "Finished a scheduled run. Tap to read it.", isQuiet: true)
    }

    /// What to say about the scheduled runs of a bot that ended while nobody watched: a failure before anything else, and
    /// nothing when they found nothing to tell. A question has a note of its own.
    static func endNote(_ agentID: String, name: String, of runs: [(status: AgentInstanceRunStatus, isNothingNew: Bool)]) -> AgentNote? {
        if runs.contains(where: { $0.status == .failed }) {
            return AgentNote(
                id: doneID(agentID), agentID: agentID, title: name, body: "A scheduled run did not finish. Tap to see why.",
                isQuiet: true)
        }
        return runs.contains { $0.status == .done && !$0.isNothingNew } ? doneNote(agentID, name: name) : nil
    }

    static func isWaitingNote(_ id: String) -> Bool { id.hasPrefix(waitingPrefix) }

    /// The words stand on a locked screen, so they hold the agent's name and nothing that it was told to do.
    static func plan(for agents: [Agent], at now: Date) -> AgentWakePlan {
        var plan = AgentWakePlan()
        var slots: [(date: Date, note: AgentNote, needsNetwork: Bool)] = []
        var dueNeeds: [Bool] = []
        for agent in agents {
            if agent.isWaiting {
                plan.waiting.append(AgentNote(
                    id: waitingID(agent.id), agentID: agent.id, title: agent.name,
                    body: "Waiting for your approval. Tap to answer."))
                // Its slots cannot run before the answer, so they are nothing to wake up for.
                continue
            }
            for schedule in agent.schedules {
                let id = readyID(schedule.id)
                if schedule.timing.dueSlot(at: now) != nil {
                    plan.dueIDs.insert(id)
                    dueNeeds.append(agent.needsNetwork)
                }
                guard let next = schedule.timing.nextSlot(after: now) else { continue }
                let note = AgentNote(
                    id: id, agentID: agent.id, title: agent.name, body: "A scheduled run is due. Tap to start it.", date: next)
                slots.append((next, note, agent.needsNetwork))
            }
        }
        slots.sort { $0.date < $1.date }
        plan.ready = slots.prefix(notesLimit).map(\.note)
        plan.nextSlot = slots.first?.date
        if let wake = wakeAt(plan, now: now) {
            plan.needsNetwork = (dueNeeds + slots.filter { $0.date <= wake }.map(\.needsNetwork)).allSatisfy(\.self)
        }
        return plan
    }

    /// When background time would help. A slot that could not run is tried again a little later, or with the next one if that
    /// comes first.
    static func wakeAt(_ plan: AgentWakePlan, now: Date) -> Date? {
        guard !plan.dueIDs.isEmpty else { return plan.nextSlot }
        let retry = now.addingTimeInterval(retryAfter)
        return plan.nextSlot.map { min($0, retry) } ?? retry
    }
}

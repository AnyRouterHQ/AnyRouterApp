import Foundation
import SwiftData
import Testing
@testable import AnyRouter

private func calendar(_ zone: String = "Europe/Lisbon") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_GB")
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func date(_ day: Int, _ hour: Int, month: Int = 1) -> Date {
    calendar().date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

struct AgentScheduleTextLogicTests {
    private func text(_ rule: AgentScheduleRule?, zone: String = "Europe/Lisbon") -> String {
        AgentScheduleTextLogic.text(rule, timeZoneID: zone, calendar: calendar())
    }

    @Test func everyRulePromisesNoExactTime() {
        #expect(text(.daily(hour: 9, minute: 5)) == "Every day, not before 09:05")
        #expect(text(.weekly(weekdays: [7, 6], hour: 10, minute: 30)) == "Weekends, not before 10:30")
        #expect(text(.once(date(3, 14))) == "Once, not before 14:00 on 3 January")
    }

    @Test func intervalsAreInHoursWhenTheyCanBe() {
        #expect(text(.interval(minutes: 60)) == "Every hour")
        #expect(text(.interval(minutes: 360)) == "Every 6 hours")
        #expect(text(.interval(minutes: 90)) == "Every 90 minutes")
    }

    /// The clock time follows the schedule's zone, so 09:00 alone would be read as the time here.
    @Test func anotherTimeZoneIsNamed() {
        #expect(text(.daily(hour: 9, minute: 0), zone: "Asia/Ho_Chi_Minh") == "Every day, not before 09:00 Ho Chi Minh time")
    }

    @Test func aRuleOfANewerVersionIsSaidToBeOne() {
        #expect(text(nil) == "Made with a newer version of the app")
    }

    @Test func aScheduleWithoutANameGoesByItsPrompt() {
        #expect(AgentScheduleTextLogic.title("Morning", prompt: "Look for news") == "Morning")
        #expect(AgentScheduleTextLogic.title(" ", prompt: "Look for news") == "Look for news")
        #expect(AgentScheduleTextLogic.held(tools: "send_note, look_up") == "Waiting on this device for send_note, look_up")
        #expect(AgentScheduleTextLogic.held(tools: nil) == "Waiting on this device for the bot's model")
        #expect(AgentScheduleTextLogic.held(tools: nil, needsSignIn: true) == "Sign in to AnyRouter to run this on this device")
        #expect(AgentScheduleTextLogic.held(tools: "look_up", needsSignIn: true) == "Waiting on this device for look_up")
    }

    private func meaning(
        _ rule: AgentScheduleRule, limit: Int = 24, model: String? = AppleFoundationEngine.modelID, fallback: String? = nil
    ) -> String {
        var setup = AgentConfig()
        (setup.maxRunsPerDay, setup.fallbackModelRef) = (limit, fallback)
        return AgentScheduleTextLogic.meaning(rule, setup: setup, modelRef: model)
    }

    /// Said before a schedule is turned on, so nobody finds out from a bill how often it ran.
    @Test func aScheduleSaysHowOftenItRuns() {
        #expect(meaning(.once(date(3, 14))).hasPrefix("This is 1 run."))
        #expect(meaning(.daily(hour: 9, minute: 0)).hasPrefix("This is 1 run a day."))
        #expect(meaning(.weekly(weekdays: [1], hour: 9, minute: 0)).hasPrefix("This is 1 run a week."))
        #expect(meaning(.weekly(weekdays: [1, 4], hour: 9, minute: 0)).hasPrefix("This is 2 runs a week."))
        #expect(meaning(.interval(minutes: 360)).hasPrefix("This is up to 4 runs a day."))
        #expect(meaning(.interval(minutes: 1_440)).hasPrefix("This is up to 1 run a day."))
        #expect(meaning(.interval(minutes: 2_880)).hasPrefix("This is less than 1 run a day."))
        #expect(meaning(.interval(minutes: 60), limit: 5).hasPrefix("This is up to 24 runs a day, and this bot stops at 5."))
        #expect(meaning(.daily(hour: 9, minute: 0)).hasSuffix("iOS decides the exact time, so a run can start later."))
    }

    @Test func aScheduleOnApplesServerModelSaysThatItsMessagesLeave() {
        let text = meaning(.daily(hour: 9, minute: 0), model: ApplePCCLogic.modelID)
        #expect(text.contains("sends its messages to Apple's Private Cloud Compute") && !text.contains("on this device"))
    }

    @Test func aScheduleSaysWhatItsRunsCost() {
        let daily = AgentScheduleRule.daily(hour: 9, minute: 0), cloud = "anyrouter/openai/gpt-5", local = "gguf/demo/gemma.gguf"
        for model in [nil, AppleFoundationEngine.modelID] {
            #expect(meaning(daily, model: model).contains("costs nothing"))
        }
        #expect(meaning(daily, model: cloud).contains("uses your AnyRouter plan and credit"))
        #expect(meaning(daily, model: local).contains("only while the app is open"))
        #expect(meaning(daily, model: local, fallback: cloud).contains("uses your AnyRouter plan and credit"), "the fallback does the run")
    }

    @Test func schedulesThatAreOnAreCounted() {
        #expect([0, 1, 3].map(AgentScheduleTextLogic.count) == ["When you ask", "1 schedule", "3 schedules"])
    }

    @Test func weekdaysAreNamedInTheOrderOfTheWeek() {
        #expect(AgentScheduleTextLogic.days(Set(1...7), calendar: calendar()) == "Every day")
        #expect(AgentScheduleTextLogic.days(Set(1...5), calendar: calendar()) == "Weekdays")
        #expect(AgentScheduleTextLogic.days([7, 1, 3], calendar: calendar()) == "Mon, Wed, Sun")
        #expect(AgentScheduleTextLogic.days([2, 9, 0], calendar: calendar()) == "Tue", "a number that is no weekday is left out")
    }

    @Test func theNextRunSaysItsDay() {
        // 5 January 2026 is a Monday.
        let now = date(5, 12)
        func next(_ date: Date) -> String { AgentScheduleTextLogic.next(date, now: now, calendar: calendar()) }
        #expect(next(date(5, 11)) == "due now")
        #expect(next(date(5, 18)) == "not before 18:00 today")
        #expect(next(date(6, 9)) == "not before 09:00 tomorrow", "less than a day away is still tomorrow")
        #expect(next(date(10, 9)) == "not before 09:00 on Saturday")
        #expect(next(date(12, 9)) == "not before 09:00 on 12 January", "the same weekday next week needs its date")
    }
}

struct AgentScheduleFormLogicTests {
    private let now = date(5, 12)

    @Test func everyRuleComesBackAsItWas() {
        let rules: [AgentScheduleRule] = [
            .once(date(9, 8)), .daily(hour: 7, minute: 15), .weekly(weekdays: [2, 4], hour: 21, minute: 0), .interval(minutes: 90),
        ]
        for rule in rules { #expect(AgentScheduleFormLogic(rule: rule, now: now).rule == rule) }
    }

    /// Looking at another kind must not lose the time typed before, and each kind starts with a rule the store takes.
    @Test func eachKindStartsValidAndKeepsTheTime() {
        var form = AgentScheduleFormLogic(rule: .daily(hour: 7, minute: 15), now: now)
        for kind in AgentScheduleFormLogic.Kind.allCases {
            form.kind = kind
            #expect(form.rule.isValid(now: now), "\(kind)")
        }
        let titles = AgentScheduleFormLogic.Kind.allCases.map(\.title)
        #expect(Set(titles).count == 4, "the picker tells the kinds apart")
        form.kind = .weekly
        #expect(form.rule == .weekly(weekdays: Set(1...5), hour: 7, minute: 15))
    }

    @Test func aWeekdayIsTurnedOnAndOff() {
        var form = AgentScheduleFormLogic(rule: .weekly(weekdays: [1], hour: 9, minute: 0), now: now)
        form.toggle(3)
        form.toggle(1)
        #expect(form.weekdays == [3])
    }

    @Test func weekdaysFollowTheCalendarsFirstDay() {
        var week = calendar()
        week.firstWeekday = 2
        #expect(AgentScheduleFormLogic.weekdayOrder(calendar: week) == [1, 2, 3, 4, 5, 6, 7])
        week.firstWeekday = 1
        #expect(AgentScheduleFormLogic.weekdayOrder(calendar: week) == [7, 1, 2, 3, 4, 5, 6])
    }
}

@MainActor
struct AgentRunTextLogicTests {
    private let context: ModelContext

    init() throws { context = ModelContext(try ModelContainer.anyRouter(inMemory: true)) }

    private func makeRun(_ trigger: AgentRunTrigger = .manual) -> AgentInstanceRun {
        let run = AgentInstanceRun(agentID: "a", trigger: trigger, now: date(5, 12))
        context.insert(run)
        return run
    }

    @Test func everyStateHasItsOwnWordsAndSymbol() {
        let states = AgentInstanceRunStatus.allCases.map(AgentRunTextLogic.state)
        #expect(Set(states.map(\.title)).count == states.count)
        #expect(Set(states.map(\.symbol)).count == states.count, "a symbol is not told apart by color alone")
    }

    @Test func everyFailureIsExplainedInPlainWords() {
        for failure in AgentRunFailure.allCases {
            #expect(!AgentRunTextLogic.shortReason(failure).contains("_"))
            #expect(AgentRunTextLogic.explanation(failure).hasSuffix("."))
        }
        #expect(Set(AgentRunFailure.allCases.map(AgentRunTextLogic.shortReason)).count == AgentRunFailure.allCases.count)
    }

    /// A run on Apple's model has no cost, and no row that says "$0.00" as if something had been counted.
    @Test func aRunShowsOnlyWhatIsKnown() {
        let labels = AgentRunTextLogic.fields(of: makeRun(), modelName: nil).map(\.label)
        #expect(labels == ["Started", "Started by"])
    }

    @Test func aFinishedCloudRunShowsItsFacts() {
        let run = makeRun(.schedule)
        run.endedAt = run.startedAt.addingTimeInterval(75)
        run.deviceName = "iPad"
        run.toolCalls = 4
        run.inputTokens = 1_200
        run.outputTokens = 80
        run.costUSD = 0.0004
        let locale = Locale(identifier: "en_US")
        let fields = AgentRunTextLogic.fields(of: run, modelName: "GPT-5", locale: locale, timeZone: .gmt)
        #expect(Array(fields.map(\.value).dropFirst(1)) == ["Schedule", "1 min, 15 sec", "GPT-5", "iPad", "4", "1,200", "80", "$0.0004"])
        #expect(fields.map(\.id) == ["Started", "Started by", "Time taken", "Model", "Ran on", "Tool calls", "Tokens in", "Tokens out", "Cost"])
    }

    @Test func aClockThatWasSetBackGivesNoNegativeTime() {
        #expect(AgentRunTextLogic.duration(-5, locale: Locale(identifier: "en_US")) == "0 sec")
    }

    @Test func everyTriggerIsNamed() {
        #expect(AgentRunTrigger.allCases.map(AgentRunTextLogic.trigger) == ["Your message", "Started by you", "Schedule"])
    }

    // MARK: - List

    private func status(paused: Bool = false, waiting: Bool = false, last: AgentInstanceRunStatus? = nil, next: Date? = nil)
        -> AgentListLogic.Status {
        let lastRun = last.map { status in
            let run = makeRun()
            run.status = status
            return run
        }
        return AgentListLogic.status(isPaused: paused, isWaiting: waiting, lastRun: lastRun, nextDue: next)
    }

    @Test func theLineSaysWhatMattersMost() {
        let due = date(6, 9)
        #expect(status(paused: true, waiting: true, last: .failed, next: due) == .waiting, "an answer is owed, paused or not")
        #expect(status(paused: true, last: .running) == .running, "pausing does not stop the run that is going")
        #expect(status(paused: true, last: .failed) == .paused)
        #expect(status(last: .failed, next: due) == .failed(.other), "a failure without a reason is still a failure")
        #expect(status(last: .done, next: due) == .next(due))
        #expect(status(last: .cancelled) == .idle)
        #expect(status() == .idle)
    }

    @Test func aFailedRunSaysWhy() {
        let run = makeRun()
        run.status = .failed
        run.failure = .noCredit
        let status = AgentListLogic.status(isPaused: false, isWaiting: false, lastRun: run, nextDue: nil)
        #expect(AgentListLogic.text(status, now: date(5, 12)) == "Last run stopped: no credit left")
        #expect(line(status, summary: "All good") == "Stopped: no credit left", "an old result does not hide the problem")
        #expect(status.asksForAttention)
    }

    private func line(
        _ status: AgentListLogic.Status, question: String? = nil, summary: String? = nil, goal: String = "Tell me the news"
    ) -> String {
        AgentListLogic.line(status, question: question, summary: summary, goal: goal, now: date(5, 12), calendar: calendar())
    }

    /// One line, and what the user has to do comes before what the bot is for.
    @Test func aRowSaysOneThing() {
        #expect(line(.waiting, question: "Set an alarm", summary: "Found it") == "Needs your OK: Set an alarm")
        #expect(line(.waiting) == "Needs your OK")
        #expect(line(.running, summary: "Found it") == "Working")
        #expect(line(.paused, summary: "Found it") == "Paused")
        #expect(line(.idle, summary: "Found it") == "Found it")
        #expect(line(.next(date(6, 9))) == "Tell me the news", "a bot that never ran says what it is for")
        #expect(line(.next(date(6, 9)), goal: "") == "Next: not before 09:00 tomorrow")
    }

    @Test func eachStateHasItsLine() {
        let now = date(5, 12)
        func text(_ status: AgentListLogic.Status) -> String { AgentListLogic.text(status, now: now, calendar: calendar()) }
        #expect(text(.waiting) == "Waits for your OK")
        #expect(text(.running) == "Working now")
        #expect(text(.paused) == "Paused. It won't run until you resume it.")
        #expect(text(.next(date(6, 9))) == "Next: not before 09:00 tomorrow")
        #expect(text(.idle) == "Runs when you ask")
        for quiet in [AgentListLogic.Status.running, .paused, .idle, .next(now)] { #expect(!quiet.asksForAttention) }
    }

    @Test func botsThatNeedAnAnswerStandFirstAndPausedOnesLast() {
        func row(_ id: String, _ status: AgentListLogic.Status, _ date: Date? = nil) -> AgentListLogic.Row {
            .init(id: id, name: id, status: status, line: "", date: date)
        }
        let rows = AgentListLogic.sorted([
            row("new", .idle), row("paused", .paused, date(9, 9)), row("old", .failed(.offline), date(3, 9)),
            row("waiting", .waiting), row("latest", .running, date(5, 9)), row("newer", .next(date(6, 9))),
        ])
        #expect(rows.map(\.id) == ["waiting", "latest", "old", "new", "newer", "paused"], "bots without news keep their order")
    }

    // MARK: - Face

    @Test func aReplyShowsOnTheFace() {
        let open = ToolStep(call: ToolCall(id: "1", name: "search", argumentsJSON: "{}"))
        var closed = open
        closed.result = ToolResult(callID: "1", name: "search", text: "Found it", isError: false)
        #expect(AgentListLogic.mood(ofReply: "", steps: []) == .thinking)
        #expect(AgentListLogic.mood(ofReply: "Hello", steps: [closed, open]) == .working)
        #expect(AgentListLogic.mood(ofReply: "Hello", steps: [closed]) == .talking)
    }

    @Test func theFaceFollowsTheState() {
        func mood(_ status: AgentListLogic.Status, reply: BotMood? = nil, done: Bool = false) -> BotMood {
            AgentListLogic.mood(status, reply: reply, isJustDone: done)
        }
        let states: [AgentListLogic.Status] = [.waiting, .running, .paused, .failed(.offline), .idle]
        let moods = states.map { mood($0) }
        #expect(moods == [.needsYou, .working, .asleep, .problem, .idle])
        #expect(mood(.waiting, reply: .talking) == .needsYou, "the question is not hidden by the words before it")
        #expect(mood(.paused, reply: .talking) == .talking, "a paused bot still answers in its chat")
        #expect(mood(.next(date(6, 9)), done: true) == .done)
        #expect(mood(.failed(.offline), done: true) == .problem, "a run that failed is not done")
        #expect(mood(.failed(.offline), reply: .thinking) == .thinking)
    }

    @Test func aSyncThatStoppedSaysWhyAndOffersOnlyAFixThatCanWork() {
        func note(_ state: AgentSyncState, isOnline: Bool = true, mayRetry: Bool = true) -> AgentListLogic.SyncNote? {
            AgentListLogic.syncNote(state, isOnline: isOnline, mayRetry: mayRetry)
        }
        #expect(note(.signedOut) == nil && note(.syncing) == nil && note(.idle(last: nil)) == nil)
        #expect(note(.needsSignIn)?.fix == .signIn)
        #expect(note(.failed("Busy."))?.text.hasSuffix("Busy.") == true && note(.failed("Busy."))?.fix == .retry)
        #expect(note(.failed("Busy."), mayRetry: false)?.fix == nil, "AnyRouter would not take it yet")
        #expect(note(.needsSignIn, isOnline: false)?.fix == nil && note(.failed("Busy."), isOnline: false)?.fix == nil)
    }
}

struct AgentFormLogicTests {
    private func tool(_ name: String, enabled: Bool = true, id: String? = nil) -> RegisteredTool {
        RegisteredTool(
            id: id ?? name, source: .builtIn, name: name, title: name, description: "", schema: "{}",
            needsApproval: false, enabled: enabled)
    }

    @Test func anAgentNeedsANameAndAGoal() {
        var draft = AgentDraft()
        draft.name = "News"
        #expect(!AgentFormLogic.canSave(draft))
        draft.setup.goal = " \n"
        #expect(!AgentFormLogic.canSave(draft), "spaces are no goal")
        draft.setup.goal = "Tell me the news"
        #expect(AgentFormLogic.canSave(draft))
        draft.name = " "
        #expect(!AgentFormLogic.canSave(draft))
    }

    @Test func onlyLocalModelsStayOutOfTheBackground() {
        #expect(AgentFormLogic.runsInBackground(nil), "no choice is Apple's model")
        #expect(AgentFormLogic.runsInBackground(AppleFoundationEngine.modelID))
        #expect(AgentFormLogic.runsInBackground("anyrouter/openai/gpt-5"))
        #expect(!AgentFormLogic.runsInBackground("gguf/demo/gemma.gguf"))
        #expect(!AgentFormLogic.runsInBackground("mlx/demo/gemma"))
    }

    /// The owner's rule: a cloud model is never called free or unlimited.
    @Test func theModelNoteSaysWhatEachKindCosts() {
        #expect(AgentFormLogic.modelNote.contains("AnyRouter models use your account's plan and credit"))
        #expect(!AgentFormLogic.modelNote.localizedCaseInsensitiveContains("free"))
        #expect(!AgentFormLogic.modelNote.localizedCaseInsensitiveContains("unlimited"))
    }

    @Test func aModelThatIsNotListedKeepsAName() {
        let model = ModelDescriptor(
            id: "anyrouter/openai/gpt-5", source: .anyrouter, displayName: "GPT-5", contextLength: nil,
            capabilities: [], sizeBytes: nil, isInstalled: true)
        #expect(AgentFormLogic.modelName(nil, in: []) == "Apple Intelligence")
        #expect(AgentFormLogic.modelName(model.id, in: [model]) == "GPT-5")
        #expect(AgentFormLogic.modelName(model.id, in: []) == "gpt-5")
    }

    @Test func savingSaysWhereTheAgentIs() {
        #expect(AgentFormLogic.savingNote(isOn: true).contains("Chats are not saved."))
        #expect(AgentFormLogic.savingNote(isOn: false).contains("stays on this device"))
        #expect(AgentFormLogic.savingNote(isOn: true, hasUnsentChanges: true).hasSuffix("Some changes are not sent yet."))
        #expect(AgentFormLogic.savingNote(isOn: true, isTooLarge: true).contains("too large for AnyRouter. It is not saved"))
        #expect(AgentFormLogic.savingNote(isOn: true, isOfAnotherAccount: true).contains("another AnyRouter account"))
    }

    @Test func aNewBotSaysWhereItWillBe() {
        #expect(AgentFormLogic.whereSaved(true).contains("AnyRouter account"))
        #expect(AgentFormLogic.whereSaved(false) == "This bot stays on this device.")
    }

    @Test func aCopyGetsTheNextFreeNumber() {
        #expect(AgentFormLogic.copyName(of: "Morning news", besides: ["Morning news"]) == "Morning news 2")
        #expect(AgentFormLogic.copyName(of: "Morning news 2", besides: ["Morning news 2", "Morning news 3"]) == "Morning news 4")
        #expect(AgentFormLogic.copyName(of: "2026", besides: []) == "2026 2", "a name that is a number stays")
        let long = String(repeating: "a", count: AgentLimits.nameLength)
        #expect(AgentFormLogic.copyName(of: long, besides: []).utf16.count <= AgentLimits.nameLength)
    }

    @Test func deletingSaysWhatGoesAndWhatStays() {
        #expect(!AgentFormLogic.deleteNote(isSaved: false).contains("AnyRouter"))
        #expect(AgentFormLogic.deleteNote(isSaved: true).contains("from AnyRouter"))
        #expect(AgentFormLogic.deleteNote(isSaved: false).contains("files"))
        #expect(AgentFormLogic.deleteNote(isSaved: true).hasSuffix("Its chat stays as a plain chat."))
    }

    /// An agent may have read untrusted text before it wrote, so the page tells its own words from the user's.
    @Test func memorySaysWhoWroteIt() {
        #expect(AgentMemorySource.allCases.map(AgentFormLogic.memorySource) == ["You wrote this", "Saved by the bot", "Tidied"])
        #expect([1, 4].map(AgentFormLogic.tidiedText) == ["Tidied 1 note", "Tidied 4 notes"])
    }

    @Test func theToolsAreCounted() {
        #expect(AgentFormLogic.toolsText(nil) == "Default")
        #expect(AgentFormLogic.toolsText([]) == "None")
        #expect(AgentFormLogic.toolsText(["a"]) == "1 tool")
        #expect(AgentFormLogic.toolsText(["a", "b"]) == "2 tools")
    }

    @Test func ownToolsStartFromTheAppsAndKeepWhatIsNotHere() {
        let tools = [tool("clock"), tool("notes", enabled: false), tool("search"), tool("search", id: "other-server")]
        #expect(AgentFormLogic.listed(tools).map(\.name) == ["clock", "notes", "search"])
        #expect(AgentFormLogic.ownTools(from: AgentFormLogic.listed(tools)) == ["clock", "search"])
        #expect(AgentFormLogic.setting("notes", on: true, in: ["clock"]) == ["clock", "notes"])
        #expect(AgentFormLogic.setting("clock", on: true, in: ["clock"]) == ["clock"], "a name is stored once")
        #expect(AgentFormLogic.setting("clock", on: false, in: ["clock", "far"]) == ["far"])
        #expect(AgentFormLogic.missing(["clock", "far"], from: tools) == ["far"])
    }
}

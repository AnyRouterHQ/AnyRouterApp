import Foundation
import Testing
@testable import AnyRouter

/// What a new bot takes from the sentence its user types.
struct BotIdeaLogicTests {
    private func rule(_ sentence: String) -> AgentScheduleRule? { BotIdeaLogic.rule(in: sentence) }

    @Test(arguments: [
        ("Every morning, tell me the news", 8, 0), ("Tell me the news every day", 9, 0), ("Sum up my day each evening", 18, 0),
        ("Every afternoon: stretch", 14, 0), ("Every night, plan tomorrow", 21, 0), ("A daily quote at 7", 7, 0),
        ("Every day at 7:30, wake me up", 7, 30), ("Every day at 7:30pm read to me", 19, 30), ("Every day at 6 pm read", 18, 0),
        ("Every evening at 7, teach me", 19, 0), ("Every evening at 11 am", 11, 0), ("Every day at 12 am", 0, 0),
        ("every day at 25", 9, 0), ("every day at 7:75", 9, 0),
    ])
    func aDailyTimeIsRead(_ sentence: String, _ hour: Int, _ minute: Int) {
        #expect(rule(sentence) == .daily(hour: hour, minute: minute))
    }

    /// Twelve is midnight at night and noon in the day.
    @Test(arguments: [
        ("Every night at 12, sum up my day", 0, 0), ("Every day at 12:30 at night, back up", 0, 30), ("Every night at 2, look", 2, 0),
        ("Every night at 9, read to me", 21, 0), ("Every night at 12 pm", 12, 0), ("Every day at 12, plan my night", 12, 0),
        ("Every day at 12, a recipe", 12, 0), ("Every day at 12 noon, plan the night at home", 12, 0), ("Every afternoon at 12", 12, 0),
        ("Every night, at 12 midday, look", 12, 0), ("Each night, plan my lunch at 12", 12, 0), ("Every night at 8, plan my lunch", 20, 0),
    ])
    func twelveIsReadAsPeopleSayIt(_ sentence: String, _ hour: Int, _ minute: Int) {
        #expect(rule(sentence) == .daily(hour: hour, minute: minute))
    }

    @Test(arguments: [
        ("Every Monday and Thursday at 10, plan my week", [1, 4], 10), ("Water the plants on Sundays", [7], 9),
        ("On weekdays at 8:00, check the trains", [1, 2, 3, 4, 5], 8), ("Every weekday, a new word", [1, 2, 3, 4, 5], 9),
        ("Ideas for weekends", [6, 7], 9), ("Every weekend morning, a recipe", [6, 7], 8), ("Every week, sum up my notes", [1], 9),
        ("A weekly plan", [1], 9), ("Every Friday evening, a film", [5], 18),
    ])
    func chosenDaysAreRead(_ sentence: String, _ days: [Int], _ hour: Int) {
        #expect(rule(sentence) == .weekly(weekdays: Set(days), hour: hour, minute: 0))
    }

    @Test func intervalsAreRead() {
        #expect(rule("Every hour, check the price") == .interval(minutes: 60))
        #expect(rule("An hourly check") == .interval(minutes: 60))
        #expect(rule("Every 6 hours, check the price") == .interval(minutes: 360))
        #expect(rule("Every 2 days, water the plants") == .interval(minutes: 2_880))
    }

    /// A wrong guess would run a bot nobody asked to run, so anything unclear is left to the user.
    @Test(arguments: [
        "Plan a week in Lisbon under 900 euros", "Meet me at 7", "Read every", "Every 5 minutes, look", "Every 0 hours, look",
        "Every 9000000000000000000 days", "Every 9000000 days", "Every page of the book", "Plan my holidays", "",
    ])
    func anythingElseRunsOnlyWhenAsked(_ sentence: String) {
        #expect(rule(sentence) == nil)
    }

    @Test func theNameIsWhatTheBotIsAbout() {
        #expect(BotIdeaLogic.name(for: "Every day at 7:30, find cheap flights to Lisbon in May") == "Cheap flights Lisbon")
        #expect(BotIdeaLogic.name(for: "Tell me when the camera's price drops below 900 euros") == "Camera's price drops")
        #expect(BotIdeaLogic.name(for: "tell me the AI news on mondays at 7pm") == "AI news")
        #expect(BotIdeaLogic.name(for: "Every day at 7") == "New bot")
        #expect(BotIdeaLogic.name(for: String(repeating: "a", count: 500)).utf16.count == AgentLimits.nameLength)
    }

    // MARK: - Draft

    private func filled(_ sentence: String, _ example: BotIdeaLogic.Example? = nil, besides others: [BotAvatar] = []) -> AgentDraft {
        var draft = AgentDraft()
        draft.icon = BotAvatar(.crown, .violet).code
        return BotIdeaLogic.fill(draft, from: sentence, example: example, besides: others)
    }

    @Test func theSentenceIsTheGoal() {
        let draft = filled(" Every morning, find flights to Lisbon.\n")
        #expect(draft.setup.goal == "Every morning, find flights to Lisbon." && draft.name == "Flights Lisbon")
        #expect(draft.icon == BotAvatar(.crown, .violet).code, "the face that is free stays")
        #expect(AgentFormLogic.canSave(draft))
    }

    /// Each one works as it is: one tap, then Create.
    @Test func everyExampleIsReadyToRun() {
        for example in BotIdeaLogic.examples {
            let draft = filled(example.sentence, example)
            #expect(draft.name == example.name && draft.icon == example.face.code)
            #expect(rule(example.sentence)?.isValid(now: .now) == true, "\(example.name)")
        }
        #expect(Set(BotIdeaLogic.examples.map(\.face.body)).count == BotIdeaLogic.examples.count)
        #expect(Set(BotIdeaLogic.examples.map(\.id)).count == BotIdeaLogic.examples.count, "a list needs one id for each")
    }

    @Test func anExampleTwiceDoesNotLookTheSame() {
        let example = BotIdeaLogic.examples[0]
        let icon = filled(example.sentence, example, besides: [example.face.with(color: .teal)]).icon
        #expect(icon == BotAvatar(.crown, .violet, mark: example.face.mark).code)
    }

    // MARK: - Hello

    @Test func aBotSaysWhatItWillDoAndWhen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .gmt
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 15 January 2027, 08:00
        let next = BotHelloLogic.plan(.next(now.addingTimeInterval(7_200)), now: now, calendar: calendar)
        #expect(next.hasPrefix("My next run is not before 10:00 today."))
        #expect(BotHelloLogic.plan(.paused, now: now).contains("paused"))
        #expect(BotHelloLogic.plan(.idle, now: now).contains("Run Now"))
        #expect(BotHelloLogic.greeting(name: "Rae") == "Hi, I'm Rae.")
        #expect(BotHelloLogic.task(goal: "Find flights")?.contains("Find flights") == true)
        #expect(BotHelloLogic.task(goal: "") == nil)
    }
}

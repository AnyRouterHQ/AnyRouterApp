import Foundation
import Testing
@testable import AnyRouter

/// The alarms iOS holds, in memory. One can ring (iOS then forgets it) or be held without the app's log knowing it.
private final class FakeAlarms: AlarmScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [UUID: AlarmPlan] = [:]
    private var failure: (any Error)?
    private var cancelFailure: (any Error)?

    var alarms: [UUID: AlarmPlan] { lock.withLock { held } }
    func fail(_ error: (any Error)?) { lock.withLock { failure = error } }
    func failCancel(_ error: (any Error)?) { lock.withLock { cancelFailure = error } }
    func ring(_ id: UUID) { lock.withLock { held[id] = nil } }
    func hold(_ id: UUID, _ plan: AlarmPlan) { lock.withLock { held[id] = plan } }
    func id(labelled label: String) -> UUID? { alarms.first { $0.value.label == label }?.key }

    func schedule(_ plan: AlarmPlan, id: UUID) async throws {
        try lock.withLock {
            if let failure { throw failure }
            held[id] = plan
        }
    }

    func scheduledIDs() throws -> Set<UUID> {
        try lock.withLock {
            if let failure { throw failure }
            return Set(held.keys)
        }
    }

    func cancel(_ id: UUID) throws {
        try lock.withLock {
            if let cancelFailure { throw cancelFailure }
            held[id] = nil
        }
    }
}

private struct ServiceDown: LocalizedError {
    var errorDescription: String? { "The alarm service is not running." }
}

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// One phone: its alarms, the app's log of them, a clock that reads Monday 30 November 2026, 20:00 UTC, and the tool
/// host a chat would use.
private struct Phone {
    let alarms: FakeAlarms
    let tools: AlarmTools
    let card: FakeCard
    let system: FakeDeviceSystem

    init(zone: String = "UTC", card: FakeCard = FakeCard(.allowOnce), system: FakeDeviceSystem = FakeDeviceSystem(.granted)) {
        let alarms = FakeAlarms(), now = instant("2026-11-30T20:00:00Z")
        self.alarms = alarms
        tools = AlarmTools(scheduler: alarms, log: DeviceAlarmLog(defaults: testDefaults()), now: { now }, timeZone: TimeZone(identifier: zone)!)
        self.card = card
        self.system = system
    }

    var host: AgentToolHost {
        AgentToolHost(builtIns: tools.all, search: nil, mcp: nil, approver: card, permissions: DevicePermissionBroker(system: system))
    }

    func call(_ name: String, _ arguments: String, id: String = "c1") async -> ToolResult {
        await host.execute(ToolCall(id: id, name: name, argumentsJSON: arguments))
    }

    var cards: [String?] { card.requests.map(\.reason) }
}

/// Device tools D3: "wake me at 6:30 on weekdays" becomes a real alarm, asked on a card that shows exactly what will be
/// set, read on the phone's own clock; the list and cancel see only the app's alarms, and every failure is a sentence.
struct AlarmToolsTests {
    @Test func theCardShowsTheExactAlarmAndTheModelGetsItsID() async throws {
        let phone = Phone()
        let result = await phone.call("alarm_set", #"{"time":"06:30","label":"Wake up","repeat":"weekdays"}"#)
        #expect(phone.cards == ["Alarm “Wake up”, tomorrow 6:30, weekdays. It sounds in silent mode."])
        let request = try #require(phone.card.requests.first)
        #expect(!request.canRemember && request.serverName == "This device")
        let (id, plan) = try #require(phone.alarms.alarms.first)
        #expect(plan == AlarmPlan(label: "Wake up", rings: .weekly(hour: 6, minute: 30, days: [.monday, .tuesday, .wednesday, .thursday, .friday])))
        #expect(result == ToolResult(
            callID: "c1", name: "alarm_set", text: "Set: Alarm “Wake up”, tomorrow 6:30, weekdays. Its id is \(AlarmTools.shortID(id)).",
            isError: false))
    }

    @Test func theTimeIsReadOnThePhonesOwnClock() async {
        // 20:00 on Monday in London is 05:00 on Tuesday in Tokyo.
        let london = Phone(zone: "UTC")
        _ = await london.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(london.cards == ["Alarm, tomorrow 6:30. It sounds in silent mode."])
        #expect(london.alarms.alarms.values.map(\.rings) == [.once(instant("2026-12-01T06:30:00Z"))])

        let tokyo = Phone(zone: "Asia/Tokyo")
        _ = await tokyo.call("alarm_set", #"{"time":"06:30"}"#)
        _ = await tokyo.call("alarm_set", #"{"time":"06:30","repeat":"weekdays"}"#, id: "c2")
        #expect(tokyo.cards == ["Alarm, today 6:30. It sounds in silent mode.", "Alarm, today 6:30, weekdays. It sounds in silent mode."])
        #expect(tokyo.alarms.alarms.values.contains { $0.rings == .once(instant("2026-11-30T21:30:00Z")) })
    }

    @Test func oneCallShowsOneCardThenTheSystemPrompt() async {
        let phone = Phone(system: FakeDeviceSystem(.notDetermined))
        let result = await phone.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(!result.isError)
        #expect(phone.cards == ["Alarm, tomorrow 6:30. It sounds in silent mode."], "the write's own card, no second card for the access")
        #expect(phone.system.requests == 1 && phone.alarms.alarms.count == 1)

        let denied = Phone(card: FakeCard(.deny), system: FakeDeviceSystem(.notDetermined))
        let no = await denied.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(no == ToolResult(callID: "c1", name: "alarm_set", text: ToolResult.deniedText, isError: true))
        #expect(denied.system.requests == 0 && denied.alarms.alarms.isEmpty)

        let refused = Phone(system: FakeDeviceSystem(.notDetermined, answers: .denied))
        let off = await refused.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(off.isError && off.display == .openSettings)
        #expect(off.text == "AnyRouter is not allowed to set alarms. The user can change this in Settings.")
        #expect(refused.card.requests.count == 1 && refused.alarms.alarms.isEmpty)
    }

    @Test func settingAsksEveryTimeAndListingNeverAsks() async {
        let phone = Phone(system: FakeDeviceSystem(.notDetermined))
        _ = await phone.call("alarm_list", "{}")
        #expect(phone.card.requests.isEmpty && phone.system.requests == 0, "a read of the app's own alarms")
        _ = await phone.call("alarm_set", #"{"time":"06:30"}"#)
        _ = await phone.call("alarm_set", #"{"time":"06:30"}"#, id: "c2")
        #expect(phone.card.requests.count == 2 && phone.card.requests.allSatisfy { !$0.canRemember })
    }

    @Test func theWordsAModelMayUse() async {
        let cases: [(String, String)] = [
            (#"{"time":"6:30 pm"}"#, "Alarm, tomorrow 18:30"),
            (#"{"time":"21:05"}"#, "Alarm, today 21:05"),
            (#"{"time":"6am","repeat":"weekends"}"#, "Alarm, Sat 6:00, weekends"),
            (#"{"time":"07:00","repeat":"daily"}"#, "Alarm, tomorrow 7:00, every day"),
            (#"{"time":"07:00","repeat":"every day"}"#, "Alarm, tomorrow 7:00, every day"),
            (#"{"time":"07:00","repeat":"mon, wed and fri"}"#, "Alarm, Wed 7:00, every Mon, Wed and Fri"),
            (#"{"time":"07:00","repeat":"Thursdays"}"#, "Alarm, Thu 7:00, every Thu"),
            (#"{"time":"07:00","repeat":"mon-fri"}"#, "Alarm, tomorrow 7:00, weekdays"),
            (#"{"time":"07:00","repeat":"Monday to Friday"}"#, "Alarm, tomorrow 7:00, weekdays"),
            (#"{"time":"07:00","repeat":"fri - sun"}"#, "Alarm, Fri 7:00, every Fri, Sat and Sun"),
            (#"{"time":"07:00","repeat":"sat-mon"}"#, "Alarm, Sat 7:00, every Mon, Sat and Sun"),
            (#"{"time":"06:30","repeat":""}"#, "Alarm, tomorrow 6:30"),
            (#"{"time":"12am","label":"  ","date":"2026-12-25"}"#, "Alarm, Fri 25 Dec 0:00"),
            (#"{"time":"12pm","date":"2027-01-05"}"#, "Alarm, Tue 5 Jan 2027 12:00"),
        ]
        for (arguments, card) in cases {
            let phone = Phone()
            let result = await phone.call("alarm_set", arguments)
            #expect(phone.cards == [card + ". It sounds in silent mode."], "\(arguments)")
            #expect(!result.isError && phone.alarms.alarms.count == 1, "\(arguments)")
        }
    }

    @Test func aCallThatCannotRunIsASentenceWithNoCard() async {
        let cases: [(String, String)] = [
            ("{}", "Missing the \"time\" argument."),
            (#"{"time":"25:00"}"#, "Could not read the time “25:00”. Give 24-hour local time like 06:30."),
            (#"{"time":"6:7"}"#, "Could not read the time “6:7”. Give 24-hour local time like 06:30."),
            (#"{"time":"6:75"}"#, "Could not read the time “6:75”. Give 24-hour local time like 06:30."),
            (#"{"time":"1:2:3"}"#, "Could not read the time “1:2:3”. Give 24-hour local time like 06:30."),
            (#"{"time":"13pm"}"#, "Could not read the time “13pm”. Give 24-hour local time like 06:30."),
            (#"{"time":"07:00","repeat":"funday"}"#,
             "Could not read the repeat days “funday”. Use weekdays, weekends, daily, or days like mon,wed,fri."),
            (#"{"time":"07:00","repeat":"weekdays","date":"2026-12-25"}"#, "Give a date or repeat days, not both."),
            (#"{"time":"07:00","date":"tomorrow"}"#, "Could not read the date “tomorrow”. Give it as YYYY-MM-DD."),
            (#"{"time":"07:00","date":"2026-02-30"}"#, "Could not read the date “2026-02-30”. Give it as YYYY-MM-DD."),
            (#"{"time":"07:00","date":"2026-11-30"}"#, "That time has already passed."),
        ]
        for (arguments, text) in cases {
            let phone = Phone()
            let result = await phone.call("alarm_set", arguments)
            #expect(result == ToolResult(callID: "c1", name: "alarm_set", text: text, isError: true), "\(arguments)")
            #expect(phone.card.requests.isEmpty && phone.alarms.alarms.isEmpty, "\(arguments)")
        }

        let phone = Phone()
        let garbled = await phone.call("alarm_set", "not json")
        #expect(phone.cards == ["This changes data in the app."], "no payload to show, so the general line")
        #expect(garbled.text == "The arguments are not a JSON object." && phone.alarms.alarms.isEmpty)
    }

    @Test func theListJoinsWhatIOSStillHoldsWithTheLog() async throws {
        let phone = Phone()
        let empty = await phone.call("alarm_list", "{}")
        #expect(empty.text == "AnyRouter has no alarms set. Alarms from the Clock app are not visible here.")

        _ = await phone.call("alarm_set", #"{"time":"06:30","label":"Wake up"}"#)
        _ = await phone.call("alarm_set", #"{"time":"07:00","label":"Gym","repeat":"mon, wed and fri"}"#, id: "c2")
        let wake = try #require(phone.alarms.id(labelled: "Wake up"))
        let gym = try #require(phone.alarms.id(labelled: "Gym"))
        let elsewhere = UUID()
        phone.alarms.ring(wake)
        phone.alarms.hold(elsewhere, AlarmPlan(label: "", rings: .once(instant("2026-12-24T07:00:00Z"))))

        let list = await phone.call("alarm_list", "{}", id: "c3")
        #expect(list == ToolResult(callID: "c3", name: "alarm_list", text: """
            Alarms AnyRouter set:
            - Alarm “Gym”, Wed 7:00, every Mon, Wed and Fri (id \(AlarmTools.shortID(gym)))
            - An alarm with no saved details (id \(AlarmTools.shortID(elsewhere)))
            """, isError: false))
        let rang = await phone.call("alarm_cancel", "{\"id\":\"\(AlarmTools.shortID(wake))\"}", id: "c4")
        #expect(rang.text == "No alarm set by AnyRouter has the id “\(AlarmTools.shortID(wake))”. alarm_list names them.", "it rang, so iOS let it go")
    }

    @Test func cancelShowsTheAlarmOnItsCardAndAnUnknownIDIsASentence() async throws {
        let phone = Phone()
        _ = await phone.call("alarm_set", #"{"time":"06:30","label":"Wake up","repeat":"weekdays"}"#)
        let wake = try #require(phone.alarms.id(labelled: "Wake up"))
        let cancelled = await phone.call("alarm_cancel", "{\"id\":\"\(AlarmTools.shortID(wake).uppercased())\"}", id: "c2")
        #expect(phone.cards.last == "Cancel the alarm “Wake up”, tomorrow 6:30, weekdays.")
        #expect(cancelled == ToolResult(
            callID: "c2", name: "alarm_cancel", text: "Cancelled the alarm “Wake up”, tomorrow 6:30, weekdays.", isError: false))
        #expect(phone.alarms.alarms.isEmpty)

        _ = await phone.call("alarm_set", #"{"time":"07:00","label":"Gym"}"#, id: "c3")
        let gym = try #require(phone.alarms.id(labelled: "Gym"))
        let byFullID = await phone.call("alarm_cancel", "{\"id\":\"\(gym.uuidString)\"}", id: "c4")
        #expect(byFullID.text == "Cancelled the alarm “Gym”, tomorrow 7:00." && phone.alarms.alarms.isEmpty)

        let elsewhere = UUID()
        phone.alarms.hold(elsewhere, AlarmPlan(label: "", rings: .once(instant("2026-12-24T07:00:00Z"))))
        let unlogged = await phone.call("alarm_cancel", "{\"id\":\"\(AlarmTools.shortID(elsewhere))\"}", id: "c5")
        #expect(phone.cards.last == "Cancel the alarm with id \(AlarmTools.shortID(elsewhere)).")
        #expect(unlogged.text == "Cancelled the alarm with id \(AlarmTools.shortID(elsewhere)).")

        let asked = phone.card.requests.count
        let unknown = await phone.call("alarm_cancel", #"{"id":"deadbeef"}"#, id: "c6")
        #expect(unknown == ToolResult(
            callID: "c6", name: "alarm_cancel", text: "No alarm set by AnyRouter has the id “deadbeef”. alarm_list names them.", isError: true))
        let missing = await phone.call("alarm_cancel", "{}", id: "c7")
        #expect(missing.text == "Missing the \"id\" argument." && missing.isError)
        #expect(phone.card.requests.count == asked, "nothing to cancel, so nothing to ask")
    }

    @Test func whatIOSRefusesIsASentence() async throws {
        let full = Phone()
        full.alarms.fail(AlarmSchedulingError.tooMany)
        let tooMany = await full.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(tooMany.text == "iOS already holds as many alarms as AnyRouter may set. Cancel one with alarm_cancel first.")

        let down = Phone()
        down.alarms.fail(ServiceDown())
        let set = await down.call("alarm_set", #"{"time":"06:30"}"#)
        #expect(set.isError && set.text == "iOS did not set the alarm: The alarm service is not running.")
        let list = await down.call("alarm_list", "{}")
        #expect(list.text == "iOS did not give the alarms: The alarm service is not running.")
        let asked = down.card.requests.count
        let cancelDown = await down.call("alarm_cancel", #"{"id":"deadbeef"}"#)
        #expect(cancelDown.text == "iOS did not give the alarms: The alarm service is not running.")
        #expect(down.card.requests.count == asked)

        let stuck = Phone()
        _ = await stuck.call("alarm_set", #"{"time":"06:30","label":"Wake up"}"#)
        let wake = try #require(stuck.alarms.id(labelled: "Wake up"))
        stuck.alarms.failCancel(ServiceDown())
        let cancel = await stuck.call("alarm_cancel", "{\"id\":\"\(AlarmTools.shortID(wake))\"}", id: "c2")
        #expect(cancel.isError && cancel.text == "iOS did not cancel the alarm: The alarm service is not running.")
        let still = await stuck.call("alarm_list", "{}", id: "c3")
        #expect(still.text.contains("Alarm “Wake up”, tomorrow 6:30"), "it is still set")
    }

    @Test func withThePhonesClockAFarDateNamesItsYear() async {
        let card = FakeCard(.allowOnce)
        let tools = AlarmTools(scheduler: FakeAlarms(), log: DeviceAlarmLog(defaults: testDefaults()))
        let host = AgentToolHost(
            builtIns: tools.all, search: nil, mcp: nil, approver: card, permissions: DevicePermissionBroker(system: FakeDeviceSystem(.granted)))
        let result = await host.execute(ToolCall(id: "c1", name: "alarm_set", argumentsJSON: #"{"time":"06:30","date":"2099-01-05"}"#))
        #expect(!result.isError)
        #expect(card.requests.map(\.reason) == ["Alarm, Mon 5 Jan 2099 6:30. It sounds in silent mode."])
    }

    @MainActor @Test func aChatsToolRegistryAsksIOSThroughItsBroker() async throws {
        let alarms = FakeAlarms()
        let defaults = testDefaults()
        let integrations = IntegrationsStore(
            defaults: defaults, credentials: FakeCredentialStore(), anyRouterToken: { nil }, session: MCPStubProtocol.session())
        let tools = AlarmTools(scheduler: alarms, log: DeviceAlarmLog(defaults: defaults)).all
        let call = ToolCall(id: "c1", name: "alarm_set", argumentsJSON: #"{"time":"06:30","date":"2099-01-05"}"#)

        let wired = ToolRegistry(
            integrations: integrations, builtIns: tools, defaults: defaults, permissions: DevicePermissionBroker(system: FakeDeviceSystem(.granted)))
        let host = try #require(wired.makeHost(approver: FakeCard(.allowOnce)))
        let set = await host.execute(call)
        #expect(!set.isError && alarms.alarms.count == 1)

        let unwired = ToolRegistry(integrations: integrations, builtIns: tools, defaults: defaults)
        let bare = try #require(unwired.makeHost(approver: FakeCard(.allowOnce)))
        let refused = await bare.execute(call)
        #expect(refused.text == ToolResult.deniedText && alarms.alarms.count == 1, "no broker, no device access")
    }

    @Test func aSmallModelReadsEachDescriptionWhole() {
        let specs = AlarmTools(scheduler: FakeAlarms(), log: DeviceAlarmLog(defaults: testDefaults())).all.map(\.spec)
        #expect(ToolProfile.compact.shaped(specs).map(\.description) == specs.map(\.description))
        #expect(specs.map(\.name) == ["alarm_set", "alarm_list", "alarm_cancel"])
    }
}

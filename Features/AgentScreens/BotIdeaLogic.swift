import Foundation

/// Reads a new bot out of the one sentence its user types: what to call it and when it runs. Plain rules and no model, so
/// it costs nothing, works offline, and the form shows what it understood before anything is made.
enum BotIdeaLogic {
    /// A ready-made start. It only fills in the text, which the user can change.
    struct Example: Identifiable {
        var name: String
        var note: String
        var sentence: String
        var face: BotAvatar
        var id: String { name }
    }

    static let examples = [
        Example(
            name: "Morning news", note: "The top stories, every day",
            sentence: "Every morning, tell me the most important news.", face: BotAvatar(.block, .violet, mark: "newspaper")),
        Example(
            name: "Language teacher", note: "A few new words each evening",
            sentence: "Every evening, teach me five new words in Spanish.", face: BotAvatar(.bubble, .teal, .round, mark: "graduationcap")),
        Example(
            name: "Weekend ideas", note: "Something to do, on Fridays",
            sentence: "Every Friday at 5 pm, give me three ideas for the weekend.", face: BotAvatar(.leaf, .green, .wide, mark: "map")),
    ]

    /// What the bot is asked at each slot. Its goal says the rest.
    static let schedulePrompt = "It's time for your work. Do it now, then tell me the result."

    /// `draft` with what the sentence says. The example brings its name, and its face unless another bot has that shape.
    static func fill(_ draft: AgentDraft, from sentence: String, example: Example?, besides others: [BotAvatar]) -> AgentDraft {
        var filled = draft
        filled.name = example?.name ?? name(for: sentence)
        filled.setup.goal = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if let face = example?.face {
            let isTaken = others.contains { $0.body == face.body }
            filled.icon = (isTaken ? BotAvatar(icon: draft.icon, id: "").with(mark: face.mark) : face).code
        }
        return filled
    }

    // MARK: - Name

    /// The first three words that say something: "Every day, find cheap flights to Lisbon" is "Cheap flights Lisbon".
    static func name(for sentence: String) -> String {
        let words = tokens(sentence).filter { !isFiller($0.lowercased()) }
        guard let first = words.first else { return "New bot" }
        let start = first.prefix(1).uppercased() + first.dropFirst()
        return AgentLimits.clip(([start] + words.dropFirst().prefix(2)).joined(separator: " "), to: AgentLimits.nameLength)
    }

    // MARK: - Time

    /// When the sentence asks for something again and again. Nil leaves the choice to the user.
    static func rule(in sentence: String) -> AgentScheduleRule? {
        let words = tokens(sentence).map { $0.lowercased() }
        let time = firstTime(in: words)
        let daily = AgentScheduleRule.daily(hour: time.hour, minute: time.minute)
        func weekly(_ days: Set<Int>) -> AgentScheduleRule { .weekly(weekdays: days, hour: time.hour, minute: time.minute) }
        for (index, word) in words.enumerated() {
            let rest = words[(index + 1)...]
            switch word {
            case "hourly": return .interval(minutes: 60)
            case "daily": return daily
            case "weekly": return weekly([1])
            case "weekdays": return weekly(Set(1...5))
            case "weekends": return weekly([6, 7])
            case "every", "each":
                let days = weekdays(rest)
                if !days.isEmpty { return weekly(days) }
                guard let unit = rest.first else { continue }
                switch unit {
                case "hour": return .interval(minutes: 60)
                case "day", "morning", "afternoon", "evening", "night": return daily
                case "week": return weekly([1])
                case "weekday": return weekly(Set(1...5))
                case "weekend": return weekly([6, 7])
                default: if let interval = interval(unit, rest.dropFirst().first) { return interval }
                }
            // "on Mondays"
            case _ where word.hasSuffix("days"):
                let days = weekdays(words[index...])
                if !days.isEmpty { return weekly(days) }
            default: break
            }
        }
        return nil
    }

    /// "every 6 hours", "every 2 days"
    private static func interval(_ number: String, _ unit: String?) -> AgentScheduleRule? {
        guard let unit, let minutes = ["hours": 60, "days": 1_440][unit], let count = Int(number) else { return nil }
        let (total, isTooLarge) = count.multipliedReportingOverflow(by: minutes)
        guard !isTooLarge, AgentScheduleFormLogic.intervals.contains(total) else { return nil }
        return .interval(minutes: total)
    }

    /// The days that `words` starts with, such as "monday and thursday": 1 is Monday.
    private static func weekdays(_ words: ArraySlice<String>) -> Set<Int> {
        var days = Set<Int>()
        for word in words where word != "and" {
            guard let day = dayNames.firstIndex(where: { word == $0 || word == $0 + "s" }) else { break }
            days.insert(day + 1)
        }
        return days
    }

    /// The clock time the sentence names, or the usual one of a part of the day, or 9:00. "Every evening at 7" is 19:00,
    /// "every night at 12" is midnight and "every night at 2" is two hours later.
    private static func firstTime(in words: [String]) -> (hour: Int, minute: Int) {
        let part = (words.compactMap { partsOfDay[$0] } + [9])[0]
        for (index, word) in words.enumerated() {
            let next = index + 1 < words.count ? words[index + 1] : nil
            guard let time = clock(word, next: next, isAnnounced: index > 0 && words[index - 1] == "at") else { continue }
            if part <= 12 || time.isExact { return (hour: time.hour, minute: time.minute) }
            // "At 12, plan my night" is about the night, not at night.
            let isAtNight = words[..<index].contains("night") || words[(index + 1)...].starts(with: ["at", "night"])
            if isAtNight, time.hour < 5 { return (hour: time.hour, minute: time.minute) }
            if isAtNight, time.hour == 12, !words.contains(where: noons.contains) { return (hour: 0, minute: time.minute) }
            return (hour: time.hour < 12 ? time.hour + 12 : time.hour, minute: time.minute)
        }
        return (hour: part, minute: 0)
    }

    private static let noons: Set<String> = ["noon", "midday", "lunch"]

    /// "7:30", "7pm", "7 pm", and a plain "7" only when "at" announces it. `isExact` says that am or pm was given.
    private static func clock(_ word: String, next: String?, isAnnounced: Bool) -> (hour: Int, minute: Int, isExact: Bool)? {
        let half: String? = ["am", "pm"].first { (half: String) -> Bool in word.hasSuffix(half) || next == half }
        let isGlued = half.map { word.hasSuffix($0) } == true
        let parts = (isGlued ? String(word.dropLast(2)) : word).split(separator: ":").map { Int($0) }
        guard half != nil || isAnnounced || parts.count == 2, let first = parts.first, let hour = first else { return nil }
        guard let minute = parts.count == 2 ? parts[1] : 0, (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        if half == "pm", hour < 12 { return (hour: hour + 12, minute: minute, isExact: true) }
        if half == "am", hour == 12 { return (hour: 0, minute: minute, isExact: true) }
        return (hour: hour, minute: minute, isExact: half != nil)
    }

    // MARK: - Words

    /// The words as they were typed, without the marks around them. The colon of "7:30" stays.
    private static func tokens(_ sentence: String) -> [String] {
        let marks = CharacterSet(charactersIn: ":'’")
        let words: [String] = sentence.split { !isPartOfWord($0) }.map { $0.trimmingCharacters(in: marks) }
        return words.filter { !$0.isEmpty }
    }

    private static func isPartOfWord(_ character: Character) -> Bool {
        if character.isLetter || character.isNumber { return true }
        return ":'’".contains(character)
    }

    private static let dayNames = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let partsOfDay = ["morning": 8, "afternoon": 14, "evening": 18, "night": 21]

    /// Whether the word says when, or only leads to what the bot is about.
    private static func isFiller(_ word: String) -> Bool {
        if leads.contains(word) || partsOfDay[word] != nil { return true }
        if Int(word) != nil || !weekdays([word]).isEmpty { return true }
        return clock(word, next: nil, isAnnounced: false) != nil
    }

    private static let leads: Set<String> = [
        "every", "each", "day", "days", "daily", "week", "weekly", "weekday", "weekdays", "weekend", "weekends", "hour", "hours",
        "hourly", "am", "pm", "a", "an", "the", "my", "me", "i", "i'm", "you", "your", "it", "its", "and", "or", "at", "on", "in",
        "to", "of", "for", "from", "with", "about", "by", "is", "are", "that", "what", "which", "when", "if", "please", "can",
        "tell", "show", "give", "send", "find", "get", "look", "check", "watch", "teach", "help", "keep", "make", "write",
        "remind", "let", "know", "want", "need", "some", "most", "new",
    ]
}

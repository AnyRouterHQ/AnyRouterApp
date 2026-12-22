import Foundation

/// What a bot does now, shown by its face.
enum BotMood: CaseIterable, Sendable {
    case idle, listening, thinking, working, talking, needsYou, done, asleep, problem

    /// What VoiceOver says for the face.
    var word: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .working: "Working"
        case .talking: "Answering"
        case .needsYou: "Needs you"
        case .done: "Done"
        case .asleep: "Paused"
        case .problem: "Something is wrong"
        }
    }

    /// A face moves only while something happens.
    var isBusy: Bool {
        switch self {
        case .listening, .thinking, .working, .talking: true
        case .idle, .needsYou, .done, .asleep, .problem: false
        }
    }
}

/// The face of a bot: a body, a color, eyes and an optional mark for what the bot is good at.
/// It is stored as a short text in the bot's `icon`, such as "a1.block.violet.tall.newspaper".
struct BotAvatar: Hashable, Sendable {
    let body: AvatarBody
    let color: AvatarColor
    let eyes: AvatarEyes
    /// An SF Symbol name.
    let mark: String?

    /// AnyRouter takes an icon of this many characters.
    static let codeLength = 64
    private static let version = "a1"

    init(_ body: AvatarBody, _ color: AvatarColor, _ eyes: AvatarEyes = .tall, mark: String? = nil) {
        self.body = body
        // A red cross is the protected emblem of the Red Cross, so this body is never red or orange, whatever was stored.
        self.color = Self.colors(for: body).contains(color) ? color : .teal
        self.eyes = eyes
        self.mark = mark
    }

    static func colors(for body: AvatarBody) -> [AvatarColor] {
        AvatarColor.allCases.filter { body != .plus || ![.red, .orange].contains($0) }
    }

    /// What a bot is good at, as SF Symbols.
    static let marks = [
        "newspaper", "airplane", "tag", "books.vertical", "book", "magnifyingglass", "creditcard", "checkmark", "pencil", "calendar",
        "envelope", "chart.bar", "chart.line.uptrend.xyaxis", "graduationcap", "lightbulb", "briefcase", "dollarsign.circle", "cart",
        "clock", "bell", "map", "house", "fork.knife", "heart", "figure.run", "leaf", "cloud.sun", "music.note", "film",
        "gamecontroller", "camera", "globe", "hammer", "curlybraces",
    ]

    // MARK: - Stored text

    /// A mark that does not fit is left out.
    var code: String {
        let face = [Self.version, body.rawValue, color.rawValue, eyes.rawValue].joined(separator: ".")
        guard let mark, (face + "." + mark).utf16.count <= Self.codeLength else { return face }
        return face + "." + mark
    }

    /// The face of a bot with this `icon`. A part that this version does not know is taken from the bot's own standard face,
    /// and the stored text stays as it is. A plain symbol, from before there were faces, becomes the mark on that face.
    init(icon: String?, id: String) {
        let standard = Self.standard(for: id)
        guard let icon, Self.isCode(icon) else {
            self.init(standard.body, standard.color, standard.eyes, mark: icon == AgentFormLogic.defaultSymbol ? nil : icon)
            return
        }
        let parts = icon.split(separator: ".", maxSplits: 4).map(String.init)
        self.init(
            Self.part(1, of: parts, else: standard.body), Self.part(2, of: parts, else: standard.color),
            Self.part(3, of: parts, else: standard.eyes), mark: parts.count > 4 ? parts[4] : nil)
    }

    /// Tells a face of any version from a symbol name: "a2.…" is one, "airplane" and "a.circle" are not.
    static func isCode(_ icon: String) -> Bool {
        let version = icon.prefix { $0 != "." }
        return version.count > 1 && version.hasPrefix("a") && version.dropFirst().allSatisfy(\.isNumber)
    }

    private static func part<Part: RawRepresentable<String>>(_ index: Int, of parts: [String], else standard: Part) -> Part {
        guard index < parts.count, let known = Part(rawValue: parts[index]) else { return standard }
        return known
    }

    // MARK: - Choosing one

    /// Our own combinations, one for each body. A new bot gets the first that is free.
    static let readyMade: [BotAvatar] = [
        .init(.round, .blue), .init(.block, .violet), .init(.tile, .teal, .round), .init(.hive, .brown, .square),
        .init(.plus, .indigo), .init(.peak, .green, .round), .init(.arch, .indigo), .init(.dome, .pink, .wide),
        .init(.pill, .graphite, .round), .init(.tower, .orange), .init(.drop, .teal), .init(.leaf, .green, .wide),
        .init(.cloud, .blue, .round), .init(.bloom, .pink), .init(.spark, .violet, .round), .init(.cog, .graphite, .square),
        .init(.shield, .indigo), .init(.ribbon, .green), .init(.house, .red, .square), .init(.bubble, .blue),
        .init(.sign, .blue), .init(.ticket, .orange), .init(.puzzle, .brown, .round), .init(.crown, .violet, .wide),
    ]

    /// The face of a bot nobody chose one for: always the same for one id, so every device shows the same.
    /// `Hasher` gives other numbers in each launch, so this is FNV-1a.
    static func standard(for id: String) -> BotAvatar {
        let hash = id.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        return readyMade[Int(hash % UInt64(readyMade.count))]
    }

    /// A ready-made face whose body no other bot has, and if possible its color neither.
    static func free(besides others: [BotAvatar]) -> BotAvatar { leastUsed(readyMade, others) }

    /// For a copy of this bot: the same color, eyes and mark on a body that is free.
    func copy(besides others: [BotAvatar]) -> BotAvatar {
        let bodies = AvatarBody.allCases.filter { $0 != body && Self.colors(for: $0).contains(color) }
        return Self.leastUsed(bodies.map { BotAvatar($0, color, eyes, mark: mark) }, others)
    }

    /// Another face, with a body that is free if there is one. The mark says what the bot does, so it stays.
    func surprise(besides others: [BotAvatar], using generator: inout some RandomNumberGenerator) -> BotAvatar {
        let used = Set(others.map(\.body)), rest = AvatarBody.allCases.filter { $0 != body }
        let free = rest.filter { !used.contains($0) }
        let next = Self.pick(free.isEmpty ? rest : free, &generator)
        return BotAvatar(next, Self.pick(Self.colors(for: next), &generator), Self.pick(AvatarEyes.allCases, &generator), mark: mark)
    }

    /// Shape first: bots have to be told apart without color.
    private static func leastUsed(_ faces: [BotAvatar], _ others: [BotAvatar]) -> BotAvatar {
        func uses(_ face: BotAvatar) -> (Int, Int) {
            (others.count(where: { $0.body == face.body }), others.count(where: { $0.color == face.color }))
        }
        return faces.dropFirst().reduce(faces[0]) { uses($1) < uses($0) ? $1 : $0 }
    }

    private static func pick<Part>(_ parts: [Part], _ generator: inout some RandomNumberGenerator) -> Part {
        parts[Int.random(in: parts.indices, using: &generator)]
    }

    /// The same body and color are hard to tell apart in a list.
    func looksLike(_ other: BotAvatar) -> Bool { body == other.body && color == other.color }

    /// Says which bot is easy to mix up with this one.
    static func note(for avatar: BotAvatar, besides others: [NamedFace]) -> String? {
        if let twin = others.first(where: { $0.avatar.looksLike(avatar) }) { return "Looks like \(twin.name)." }
        let same = others.filter { $0.avatar.body == avatar.body }.map(\.name)
        return same.isEmpty ? nil : "\(same.formatted()) \(same.count == 1 ? "has" : "have") the same shape in another color."
    }

    func with(body: AvatarBody) -> BotAvatar { BotAvatar(body, color, eyes, mark: mark) }
    func with(color: AvatarColor) -> BotAvatar { BotAvatar(body, color, eyes, mark: mark) }
    func with(eyes: AvatarEyes) -> BotAvatar { BotAvatar(body, color, eyes, mark: mark) }
    func with(mark: String?) -> BotAvatar { BotAvatar(body, color, eyes, mark: mark) }
}

/// Another bot of the user, for telling faces apart.
struct NamedFace: Equatable, Sendable {
    var name: String
    var avatar: BotAvatar
}

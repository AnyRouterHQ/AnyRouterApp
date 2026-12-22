import Foundation

/// What a run that nobody watches could carry out besides the user's words.
struct AgentKnowledge: Sendable {
    /// What the agent remembers.
    var notes: [String] = []
    /// What its tools read: pages, files and other answers.
    var passages: [String] = []
}

/// Text a page or a search result gives the model is not the user's word, yet the model may act on it. A tool that
/// runs without asking could then send chat text to any server by putting it in a URL or a search. These rules ask
/// first in the cases that can carry data out:
///
/// - A URL goes out only unasked when its host appears in what the user wrote or attached in this chat.
///   (So fetching a link the user pasted is silent; fetching a link from a search result asks, with the full URL.)
/// - A search query that repeats a passage of 80 or more characters of the user's text asks. Ordinary searches,
///   including ones that quote a few words, stay silent.
///
/// With `knowledge` nobody is there to see what goes out, so the rules for all that leaves the device are tighter: the user
/// gave the whole address and not only its host, and nothing repeats a passage of what the agent read or a note it keeps.
struct ExfiltrationGuard: Sendable {
    static let verbatimLimit = 80
    /// A note is short, so it counts when it goes out whole. Below this it is too common to say anything.
    static let noteLimit = 24

    private let userTexts: [String]
    private let normalizedTexts: [String]
    private let knowledge: (@MainActor @Sendable () -> AgentKnowledge)?

    /// `offeredTexts` are the user's messages in the words of a model: they are kept from leaving like the others, but give
    /// no address.
    init(userTexts: [String], offeredTexts: [String] = [], knowledge: (@MainActor @Sendable () -> AgentKnowledge)? = nil) {
        self.userTexts = userTexts
        self.knowledge = knowledge
        normalizedTexts = (userTexts + offeredTexts).map(Self.normalize)
    }

    /// Why a call that needs no approval of its own has to ask, and the addresses it is about.
    func concern(in arguments: JSONValue, query: String?, leavesDevice: Bool) async -> (reason: String, urls: [String])? {
        guard let knowledge else {
            let urls = unsuppliedURLs(in: arguments)
            if !urls.isEmpty { return ("This address is not in your messages.", urls) }
            guard let query, repeatsUserText(query) else { return nil }
            return ("This search repeats a long passage of the chat.", [])
        }
        guard leavesDevice else { return nil }
        let addresses = Set(Self.addresses(in: arguments)).sorted { $0.count > $1.count }
        let given = Set(userTexts.flatMap(Self.givenAddresses))
        let unknown = addresses.filter { !given.contains(Self.canonical($0)) }
        if !unknown.isEmpty { return ("You did not give the bot this address.", unknown) }
        let known = await knowledge()
        let texts = normalizedTexts + known.passages.map(Self.normalize)
        let notes = known.notes.map(Self.normalize).filter { $0.count >= Self.noteLimit }
        for text in Self.strings(in: arguments) {
            // An address from the user may be long, and is theirs to send.
            let probe = Self.normalize(addresses.reduce(text) { $0.replacingOccurrences(of: $1, with: " ") })
            if notes.contains(where: { probe.contains($0) }) || Self.repeatsPassage(probe, of: texts) {
                return ("This sends text from the chat, a file or the bot's memory.", [])
            }
        }
        return nil
    }

    private static func strings(in value: JSONValue) -> [String] {
        switch value {
        case .string(let text): return [text]
        case .array(let items): return items.flatMap { strings(in: $0) }
        case .object(let fields): return fields.values.flatMap { strings(in: $0) }
        default: return []
        }
    }

    /// Parts of the names of arguments that take an address without a scheme.
    private static let addressNames = ["url", "uri", "link", "domain", "host", "site"]

    /// The URLs in the arguments, and all of an argument that is named one.
    private static func addresses(in value: JSONValue, isAddress: Bool = false) -> [String] {
        switch value {
        case .string(let text): return isAddress && !text.isEmpty ? [text] : urls(in: value)
        case .array(let items): return items.flatMap { addresses(in: $0, isAddress: isAddress) }
        case .object(let fields):
            return fields.flatMap { field in
                let name = field.key.lowercased()
                return addresses(in: field.value, isAddress: addressNames.contains { name.contains($0) })
            }
        default: return []
        }
    }

    /// The addresses the user wrote, also without a scheme.
    private static func givenAddresses(in text: String) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).filter { $0.contains(".") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}<>\"'")) }
        return (urls(in: .string(text)) + words).map(canonical)
    }

    /// The same page written in two ways: the scheme, the case of the host and a last slash say nothing.
    private static func canonical(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = text.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) { text.removeSubrange(scheme) }
        if text.hasSuffix("/") { text.removeLast() }
        let host = text.prefix { !"/?#".contains($0) }
        return host.lowercased() + text.dropFirst(host.count)
    }

    private static let urlPattern = try! NSRegularExpression(pattern: "https?://[^\\s\"'<>\\\\]+", options: [.caseInsensitive])

    static func urls(in value: JSONValue) -> [String] {
        switch value {
        case .string(let text):
            let range = NSRange(text.startIndex..., in: text)
            return urlPattern.matches(in: text, range: range).compactMap { match in
                Range(match.range, in: text).map { String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}")) }
            }
        case .array(let items): return items.flatMap { urls(in: $0) }
        case .object(let fields): return fields.values.flatMap { urls(in: $0) }
        default: return []
        }
    }

    func unsuppliedURLs(in arguments: JSONValue) -> [String] {
        var seen = Set<String>()
        return Self.urls(in: arguments).filter { seen.insert($0).inserted && !isSupplied($0) }
    }

    /// An unparseable URL counts as not supplied.
    func isSupplied(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host()?.lowercased(), !host.isEmpty else { return false }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let pattern = "(?<![A-Za-z0-9.-])(?:www\\.)?" + NSRegularExpression.escapedPattern(for: bare)
            + "(?![A-Za-z0-9-]|\\.[A-Za-z0-9])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        return userTexts.contains { regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
    }

    func repeatsUserText(_ query: String) -> Bool {
        Self.repeatsPassage(Self.normalize(String(query.prefix(2_000))), of: normalizedTexts)
    }

    private static func repeatsPassage(_ probe: String, of texts: [String]) -> Bool {
        let characters = Array(probe)
        guard characters.count >= verbatimLimit else { return false }
        // Each passage has at least one of these blocks whole, so most texts are done after a few looks.
        let half = verbatimLimit / 2
        let blocks = stride(from: 0, through: characters.count - half, by: half).map { String(characters[$0..<($0 + half)]) }
        let candidates = texts.filter { text in blocks.contains { text.contains($0) } }
        guard !candidates.isEmpty else { return false }
        return (0...(characters.count - verbatimLimit)).contains { start in
            let window = String(characters[start..<(start + verbatimLimit)])
            return candidates.contains { $0.contains(window) }
        }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

import Foundation

/// What a model can do (agent v2 K1c). The app's own capabilities are typed. Any other tag a server or the catalog sends
/// ("function-calling", "decision", "systemone") is kept as it came, so a cached model list reads and writes back the
/// same, and an unknown tag never fails a decode. Written as the sorted list of strings the API and the cache use.
struct ModelCapabilities: Hashable, Sendable, Codable, ExpressibleByArrayLiteral {
    enum Capability: String, CaseIterable, Sendable {
        case chat, vision, tools, reasoning
    }

    private(set) var known: Set<Capability> = []
    /// Every tag that is not one of the app's own.
    private(set) var tags: Set<String> = []

    init(_ strings: some Sequence<String>) {
        for string in strings {
            if let capability = Capability(rawValue: string) { known.insert(capability) } else { tags.insert(string) }
        }
    }

    init(arrayLiteral elements: Capability...) {
        known = Set(elements)
    }

    init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([String].self))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(strings)
    }

    func contains(_ capability: Capability) -> Bool { known.contains(capability) }

    /// A tag the app does not model, such as the "systemone" of a decision model.
    func contains(tag: String) -> Bool { tags.contains(tag) }

    mutating func insert(_ capability: Capability) { known.insert(capability) }

    mutating func remove(_ capability: Capability) { known.remove(capability) }

    /// Every capability and tag, sorted: what the cache and the catalog store.
    var strings: [String] { (known.map(\.rawValue) + tags).sorted() }
}

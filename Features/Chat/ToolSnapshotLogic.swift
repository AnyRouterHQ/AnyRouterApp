import Foundation

/// One tool list per chat (agent v2 U7). A provider caches the tools first, then the system message, then the messages,
/// so a tool that moves or leaves rewrites every byte after it. The chat keeps the names in the order its first message
/// listed them, and a tool that joins later goes at the end.
enum ToolSnapshotLogic {
    /// `snapshot` with the names it does not have yet added at the end, in their order.
    static func extended(_ snapshot: [String], with names: [String]) -> [String] {
        var list = snapshot
        for name in names where !list.contains(name) { list.append(name) }
        return list
    }

    /// `specs` in the snapshot's order. A spec the snapshot does not name goes after the ones it does.
    static func ordered(_ specs: [ToolSpec], by snapshot: [String]) -> [ToolSpec] {
        let place = Dictionary(snapshot.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let rank = { (spec: ToolSpec) in place[spec.name] ?? snapshot.count }
        return specs.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

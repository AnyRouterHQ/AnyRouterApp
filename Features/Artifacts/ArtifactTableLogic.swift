import Foundation

struct ArtifactTable: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let rows: [[String]]
}

/// Reads a `.sheet.json` file (https://anyrouter.dev/artifacts.md, the spreadsheet example: `tabs`, each with a `name`
/// and `rows` of cells) into tables of text. A formula cell shows its formula: the device does not compute it.
enum ArtifactTableLogic {
    /// Nil when the file has no tab the app can read, so the viewer shows the source instead.
    static func tabs(from data: Data) -> [ArtifactTable]? {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data), let tabs = root["tabs"]?.array else { return nil }
        let tables = tabs.enumerated().compactMap { index, tab -> ArtifactTable? in
            guard let rows = tab["rows"]?.array else { return nil }
            let cells = rows.map { row in (row.array ?? []).map(text) }
            let width = cells.map(\.count).max() ?? 0
            let name = tab["name"]?.string ?? "Sheet \(index + 1)"
            return ArtifactTable(id: String(index), name: name, rows: cells.map { $0 + Array(repeating: "", count: width - $0.count) })
        }
        return tables.isEmpty ? nil : tables
    }

    static func text(_ cell: JSONValue) -> String {
        switch cell {
        case .string(let value): return value
        case .number(let value): return value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null, .array, .object: return ""
        }
    }
}

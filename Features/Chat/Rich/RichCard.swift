import Foundation

/// A card inside a reply, which any model can write: a fenced block named `card` with one JSON object.
///
///     ```card
///     {"kind":"checklist","title":"Pack for Lisbon","items":["Passport",{"text":"Charger","done":true}]}
///     ```
///
/// The model fills the fields and the app draws them. The text is untrusted. It is plain by the time it is here: no
/// Markdown, no hidden link, no control character. A block that breaks a limit is no card, so all of it shows as text and
/// nothing is cut without a word.
struct RichCard: Equatable, Sendable {
    /// The newest version of the kinds below. A block that names a later one (`"v":2`) shows as text.
    static let version = 1

    enum Kind: String, CaseIterable, Sendable { case checklist, choice, table, chart, figures, draft, timeline, digest }

    struct Check: Equatable, Sendable {
        var text: String
        var isDone = false
    }

    struct Choice: Equatable, Sendable {
        struct Option: Equatable, Sendable {
            var title: String
            var detail: String?
            var isSuggested = false
        }

        var options: [Option]
        /// More than one may be ticked before the answer is sent.
        var takesMany = false
    }

    struct Cells: Equatable, Sendable {
        /// The first column names the rows.
        var columns: [String]
        /// Each row has one cell for each column.
        var rows: [[String]]
    }

    struct Graph: Equatable, Sendable {
        enum Style: String, Sendable { case bar, line }

        struct Point: Equatable, Sendable {
            var label: String
            var value: Double
        }

        var style: Style
        var unit: String?
        var points: [Point]
    }

    struct Figure: Equatable, Sendable {
        var value: String
        var label: String
        var change: String?
    }

    struct Entry: Equatable, Sendable {
        var when: String?
        var title: String
        var detail: String?
        var amount: String?
    }

    /// A page the model picked. `RichSource.articles` finds it in the search results; `title` is only for the text form.
    struct Article: Equatable, Sendable {
        var title: String?
        var link: String
    }

    enum Content: Equatable, Sendable {
        case checklist([Check])
        case choice(Choice)
        case table(Cells)
        case chart(Graph)
        case figures([Figure])
        case draft(String)
        case timeline([Entry])
        case digest([Article])
    }

    var title: String?
    /// The tool, or the tool call, the model says the numbers are from. `RichSource` checks it.
    var source: String?
    var content: Content

    var kind: Kind {
        switch content {
        case .checklist: .checklist
        case .choice: .choice
        case .table: .table
        case .chart: .chart
        case .figures: .figures
        case .draft: .draft
        case .timeline: .timeline
        case .digest: .digest
        }
    }
}

enum RichLimits {
    static let bytes = 16_000
    static let cards = 8
    static let title = 120
    static let label = 120
    static let value = 240
    static let unit = 24
    static let draft = 2_000
    static let checks = 1...30
    static let options = 2...5
    static let columns = 2...8
    static let rows = 1...50
    static let points = 2...60
    static let figures = 1...3
    static let entries = 1...14
    static let articles = 1...10
    static let address = 500
    static let magnitude = 1e15
}

// MARK: - Reading

extension RichCard {
    /// Nil when the JSON is broken, of an unknown kind or version, or over a limit.
    /// `isWhole: false` reads a block that is still arriving: what is not there yet is left out.
    static func decode(_ json: String, isWhole: Bool = true) -> RichCard? {
        guard json.utf8.count <= RichLimits.bytes, let wire = try? JSONDecoder().decode(Wire.self, from: Data(json.utf8)) else { return nil }
        return try? Reader(isWhole: isWhole).card(wire)
    }

    /// The kind a block names, also one the app does not know. Nil while it has not arrived.
    static func kindName(in json: String) -> String? {
        struct Named: Decodable {
            var kind: String?
            var type: String?
        }
        let named = try? JSONDecoder().decode(Named.self, from: Data(json.utf8))
        return named?.kind ?? named?.type
    }

    /// Models mix up the names of the fields, so each list and each name of a thing has more than one.
    private struct Wire: Decodable {
        var kind: String?
        var type: String?
        var v: Int?
        var title: Loose?
        var question: Loose?
        var source: Loose?
        var items: [Item]?
        var options: [Item]?
        var points: [Item]?
        var entries: [Item]?
        var many: Bool?
        var columns: [Item]?
        var rows: [[Loose?]]?
        var style: String?
        var unit: Loose?
        var text: Loose?
    }

    /// A string, or the number or boolean a model wrote without quotes.
    private struct Loose: Decodable {
        var text: String

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                text = string
            } else if let whole = try? container.decode(Int64.self) {
                text = String(whole)
            } else if let number = try? container.decode(Double.self) {
                text = String(number)
            } else {
                text = try container.decode(Bool.self) ? "true" : "false"
            }
        }
    }

    /// An object, or only its name.
    private struct Item: Decodable {
        var name: Loose?
        var value: Loose?
        var detail: Loose?
        var change: Loose?
        var when: Loose?
        var amount: Loose?
        var done: Bool?
        var suggested: Bool?
        var url: String?

        enum CodingKeys: String, CodingKey { case title, text, label, name, value, detail, change, when, time, amount, done, suggested, url }

        init(from decoder: any Decoder) throws {
            if let alone = try? decoder.singleValueContainer().decode(Loose.self) {
                name = alone
                return
            }
            let object = try decoder.container(keyedBy: CodingKeys.self)
            for key in [CodingKeys.title, .text, .label, .name] where name == nil {
                name = try object.decodeIfPresent(Loose.self, forKey: key)
            }
            value = try object.decodeIfPresent(Loose.self, forKey: .value)
            detail = try object.decodeIfPresent(Loose.self, forKey: .detail)
            change = try object.decodeIfPresent(Loose.self, forKey: .change)
            when = try object.decodeIfPresent(Loose.self, forKey: .when) ?? object.decodeIfPresent(Loose.self, forKey: .time)
            amount = try object.decodeIfPresent(Loose.self, forKey: .amount)
            done = try object.decodeIfPresent(Bool.self, forKey: .done)
            suggested = try object.decodeIfPresent(Bool.self, forKey: .suggested)
            url = try object.decodeIfPresent(String.self, forKey: .url)
        }
    }

    private struct Unfit: Error {}

    private struct Reader {
        let isWhole: Bool

        func card(_ wire: Wire) throws -> RichCard {
            guard let name = wire.kind ?? wire.type, let kind = Kind(rawValue: name.lowercased()),
                  wire.v.map({ (1...RichCard.version).contains($0) }) ?? true else { throw Unfit() }
            return RichCard(title: try optional(wire.title ?? wire.question, RichLimits.title),
                            source: try optional(wire.source, RichLimits.label), content: try content(kind, wire))
        }

        private func content(_ kind: Kind, _ wire: Wire) throws -> Content {
            switch kind {
            case .checklist:
                .checklist(try items(wire.items, RichLimits.checks).map { Check(text: try name($0), isDone: $0.done == true) })
            case .choice: .choice(try choice(wire))
            case .table: .table(try cells(wire))
            case .chart: .chart(try graph(wire))
            case .figures: .figures(try items(wire.items, RichLimits.figures).map(figure))
            case .draft: .draft(try draft(wire.text))
            case .timeline: .timeline(try items(wire.entries ?? wire.items, RichLimits.entries).map(entry))
            case .digest: .digest(try articles(wire.items))
            }
        }

        /// While a block arrives, an item without its name yet is left out.
        private func items(_ items: [Item]?, _ range: ClosedRange<Int>) throws -> [Item] {
            var items = items ?? []
            if !isWhole { items.removeAll { $0.name == nil } }
            try check(items.count, in: range)
            return items
        }

        private func check(_ count: Int, in range: ClosedRange<Int>) throws {
            guard count <= range.upperBound, !isWhole || count >= range.lowerBound else { throw Unfit() }
        }

        private func name(_ item: Item) throws -> String { try required(item.name, RichLimits.label) }

        private func choice(_ wire: Wire) throws -> Choice {
            var options = try items(wire.options ?? wire.items, RichLimits.options).map { (item: Item) throws -> Choice.Option in
                Choice.Option(title: try name(item), detail: try optional(item.detail, RichLimits.value), isSuggested: item.suggested == true)
            }
            if let first = options.firstIndex(where: \.isSuggested) {
                for index in options.indices where index > first { options[index].isSuggested = false }
            }
            return Choice(options: options, takesMany: wire.many == true)
        }

        private func cells(_ wire: Wire) throws -> Cells {
            let columns = wire.columns ?? []
            let rows = wire.rows ?? []
            try check(columns.count, in: RichLimits.columns)
            try check(rows.count, in: RichLimits.rows)
            // The corner over the row names is often empty, and so is a cell the model has nothing for.
            let names = try columns.map { try optional($0.name, RichLimits.label) ?? "" }
            let cells = try rows.map { (row: [Loose?]) throws -> [String] in
                guard row.count <= names.count else { throw Unfit() }
                let texts = try row.map { try optional($0, RichLimits.value) ?? "" }
                return texts + Array(repeating: "", count: names.count - texts.count)
            }
            return Cells(columns: names, rows: cells)
        }

        private func graph(_ wire: Wire) throws -> Graph {
            guard let style = Graph.Style(rawValue: (wire.style ?? Graph.Style.bar.rawValue).lowercased()) else { throw Unfit() }
            let points = try items(wire.points ?? wire.items, RichLimits.points).filter { isWhole || $0.value != nil }
                .map { (item: Item) throws -> Graph.Point in
                    guard let value = item.value.flatMap({ Double($0.text) }), abs(value) <= RichLimits.magnitude else { throw Unfit() }
                    return Graph.Point(label: try name(item), value: value)
                }
            return Graph(style: style, unit: try optional(wire.unit, RichLimits.unit), points: points)
        }

        private func figure(_ item: Item) throws -> Figure {
            Figure(value: try required(item.value, RichLimits.unit), label: try name(item), change: try optional(item.change, RichLimits.label))
        }

        private func entry(_ item: Item) throws -> Entry {
            Entry(when: try optional(item.when, RichLimits.unit), title: try name(item),
                  detail: try optional(item.detail, RichLimits.value), amount: try optional(item.amount, RichLimits.unit))
        }

        /// While a block arrives, an article without its address yet is left out.
        private func articles(_ items: [Item]?) throws -> [Article] {
            let articles = try (items ?? []).map { item in
                Article(title: item.url == nil ? nil : try optional(item.name, RichLimits.value),
                        link: RichText.withoutHiddenCharacters(item.url ?? item.name?.text ?? ""))
            }.filter { isWhole || $0.link.contains("://") }
            try check(articles.count, in: RichLimits.articles)
            guard articles.allSatisfy({ !$0.link.isEmpty && $0.link.count <= RichLimits.address }) else { throw Unfit() }
            return articles
        }

        /// Word for word: line breaks and marks are part of what the person sends.
        private func draft(_ text: Loose?) throws -> String {
            let draft = RichText.withoutHiddenCharacters(text?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard draft.count <= RichLimits.draft, !isWhole || !draft.isEmpty else { throw Unfit() }
            return draft
        }

        private func required(_ loose: Loose?, _ limit: Int) throws -> String {
            if let text = try optional(loose, limit) { return text }
            if isWhole { throw Unfit() }
            return ""
        }

        private func optional(_ loose: Loose?, _ limit: Int) throws -> String? {
            guard let loose else { return nil }
            let text = RichText.plain(loose.text)
            guard text.count <= limit else { throw Unfit() }
            return text.isEmpty ? nil : text
        }
    }
}

// MARK: - As text

extension RichCard {
    /// The card in words: what Copy, Share, Read Aloud, the chat list and a later prompt use, where no card can be drawn.
    var text: String {
        let isInBody = switch content {
        case .chart, .draft: true
        default: false
        }
        return [isInBody ? nil : title.map { "**\($0)**" }, body].compactMap { $0 }.joined(separator: "\n\n")
    }

    private var body: String {
        switch content {
        case .checklist(let checks): return checks.map { "- [\($0.isDone ? "x" : " ")] \($0.text)" }.joined(separator: "\n")
        case .choice(let choice):
            return choice.options.enumerated().map { index, option in
                let words = [option.title, option.detail].compactMap { $0 }.joined(separator: ", ")
                return "\(index + 1). \(words)" + (option.isSuggested ? " (\(Self.suggested))" : "")
            }.joined(separator: "\n")
        case .table(let cells):
            return ([cells.columns, cells.columns.map { _ in "---" }] + cells.rows)
                .map { "| " + $0.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |" }
                .joined(separator: "\n")
        case .chart(let graph):
            let head = [title, graph.unit].compactMap { $0 }.joined(separator: ", ")
            let points = graph.points.map { "\($0.label) \(graph.text($0.value))" }.joined(separator: ", ")
            return head.isEmpty ? points : "\(head): \(points)"
        case .figures(let figures):
            return figures.map { "\($0.value) \($0.label)" + ($0.change.map { " (\($0))" } ?? "") }.joined(separator: ", ")
        case .draft(let text): return text
        case .timeline(let entries):
            return entries.map { entry in
                let words = [entry.title, entry.detail, entry.amount].compactMap { $0 }.joined(separator: ", ")
                return "- " + [entry.when, words].compactMap { $0 }.joined(separator: ": ")
            }.joined(separator: "\n")
        case .digest(let articles):
            return articles.map { "- " + [$0.title, $0.link].compactMap { $0 }.joined(separator: ": ") }.joined(separator: "\n")
        }
    }

    static var suggested: String { String(localized: "Suggested") }

    /// Every string the card shows, for `RichSource`.
    var words: [String] {
        let shown: [String?] = switch content {
        case .checklist(let checks): checks.map(\.text)
        case .choice(let choice): choice.options.flatMap { [$0.title, $0.detail] }
        case .table(let cells): cells.columns + cells.rows.joined()
        case .chart(let graph): [graph.unit] + graph.points.flatMap { [$0.label, String($0.value)] }
        case .figures(let figures): figures.flatMap { [$0.value, $0.label, $0.change] }
        case .draft(let text): [text]
        case .timeline(let entries): entries.flatMap { [$0.when, $0.title, $0.detail, $0.amount] }
        case .digest(let articles): articles.map(\.title)
        }
        return ([title] + shown).compactMap { $0 }
    }
}

extension RichCard.Cells {
    /// The rows with tabs between the cells, which a spreadsheet takes as a table.
    var pasted: String { ([columns] + rows).map { $0.map(Self.inert).joined(separator: "\t") }.joined(separator: "\n") }

    /// A spreadsheet runs a cell that starts with one of these marks as a formula, and a model wrote the cell. A plain
    /// number with its sign stays a number.
    private static func inert(_ cell: String) -> String {
        guard let first = cell.first, "=+-@".contains(first) else { return cell }
        return cell.wholeMatch(of: /[+-]\p{Sc}?[0-9][0-9.,]* ?[%\p{Sc}]?/) == nil ? "'" + cell : cell
    }

    /// The columns of numbers, which line up at their end. A column is one when each cell that is filled starts with a
    /// number, after its sign or currency.
    var numbered: Set<Int> {
        Set(columns.indices.dropFirst().filter { column in
            let cells = rows.map { $0[column] }.filter { !$0.isEmpty }
            return !cells.isEmpty && cells.allSatisfy { $0.first { $0.isLetter || $0.isNumber }?.isNumber == true }
        })
    }
}

extension RichCard.Graph {
    /// The value in the reader's number format, with as many decimals as the most exact point: 1.7 and 2.0.
    func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(decimals))) }

    /// Bars with long names lie on their side.
    var isSideways: Bool { style == .bar && points.count <= 12 && points.contains { $0.label.count > 6 } }

    /// The points as a table with two columns.
    var cells: RichCard.Cells {
        RichCard.Cells(columns: ["", unit ?? String(localized: "Value")], rows: points.map { [$0.label, text($0.value)] })
    }

    private var decimals: Int {
        points.map { point in
            let parts = String(point.value).split(separator: ".")
            return parts.count == 2 && parts[1] != "0" && !parts[1].contains("e") ? min(parts[1].count, 4) : 0
        }.max() ?? 0
    }
}

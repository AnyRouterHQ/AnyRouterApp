import SwiftUI
import UIKit

/// Three columns and five rows at most. More of either opens on its own page, so nothing scrolls sideways in the chat and
/// the swipe back always works.
struct RichTable: View {
    static let columns = 3
    static let rows = 5

    let title: String?
    let cells: RichCard.Cells
    let isWhole: Bool
    let source: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsAll = false

    var body: some View {
        let isCut = cells.columns.count > Self.columns || cells.rows.count > Self.rows
        RichCardFrame(title: title, footnote: source) {
            Group {
                if cells.rows.isEmpty {
                    RichPlaceholderRow()
                } else if typeSize.isAccessibilitySize {
                    list
                } else {
                    grid
                }
            }
            // The columns move until the last row is there, so the words come then, in the room they already have.
            .redacted(reason: isWhole ? [] : .placeholder)
            if isWhole, isCut { RichShowAll(count: cells.rows.count) { showsAll = true } }
        }
        .sheet(isPresented: $showsAll) { RichTablePage(title: title, cells: cells, source: source) }
    }

    private var grid: some View {
        let numbered = cells.numbered
        let shown = Array(cells.columns.indices.prefix(Self.columns))
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                ForEach(shown, id: \.self) { column in
                    Text(cells.columns[column])
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: column == 0 ? .infinity : nil, alignment: .leading)
                        .padding(.bottom, 6)
                        // Read with each cell.
                        .accessibilityHidden(true)
                        .gridColumnAlignment(numbered.contains(column) ? .trailing : .leading)
                }
            }
            ForEach(Array(cells.rows.prefix(Self.rows).enumerated()), id: \.offset) { _, row in
                Divider()
                GridRow {
                    ForEach(shown, id: \.self) { column in
                        Text(row[column].isEmpty ? "—" : row[column])
                            .font(column == 0 ? .subheadline.weight(.semibold) : .subheadline)
                            .monospacedDigit()
                            .multilineTextAlignment(numbered.contains(column) ? .trailing : .leading)
                            .padding(.vertical, 12)
                            .accessibilityLabel(Self.spoken(row[column], in: cells.columns[column]))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var list: some View {
        RichRows(items: Array(cells.rows.prefix(Self.rows))) { _, row in
            VStack(alignment: .leading, spacing: 2) {
                Text(row[0])
                Text(row.dropFirst().prefix(Self.columns - 1).filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        }
    }

    private static func spoken(_ cell: String, in column: String) -> String {
        let cell = cell.isEmpty ? String(localized: "Nothing") : cell
        return column.isEmpty ? cell : "\(column): \(cell)"
    }
}

/// Opens the page that has what a card in the chat has no room for.
struct RichShowAll: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Show All \(count)").font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: ARTheme.controlSize, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reply.card.showAll")
    }
}

/// Every row and column of a table, one row after the other, so it reads at any text size.
struct RichTablePage: View {
    let title: String?
    let cells: RichCard.Cells
    let source: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(cells.rows.enumerated()), id: \.offset) { index, row in
                    Section {
                        ForEach(cells.columns.indices.dropFirst(), id: \.self) { column in
                            LabeledContent(cells.columns[column], value: row[column].isEmpty ? "—" : row[column])
                        }
                    } header: {
                        Text(row[0])
                    } footer: {
                        if index == cells.rows.count - 1, let source { Text(source) }
                    }
                }
            }
            .navigationTitle(title ?? String(localized: "Table"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = cells.pasted }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

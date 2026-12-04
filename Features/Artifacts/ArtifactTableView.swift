import SwiftUI

/// A sheet artifact as a grid of text: the first row reads as the header, and several tabs get a picker.
struct ArtifactTableView: View {
    let tables: [ArtifactTable]
    @State private var selected = 0

    var body: some View {
        VStack(spacing: 0) {
            if tables.count > 1 {
                Picker("Sheet", selection: $selected) {
                    ForEach(Array(tables.enumerated()), id: \.element.id) { index, table in Text(table.name).tag(index) }
                }
                .pickerStyle(.segmented)
                .padding()
            }
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    ForEach(Array(tables[selected].rows.enumerated()), id: \.offset) { index, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(cell).font(index == 0 ? .subheadline.bold() : .subheadline)
                            }
                        }
                        if index == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .textSelection(.enabled)
                .padding()
            }
        }
        .accessibilityIdentifier("artifacts.viewer.table")
    }
}

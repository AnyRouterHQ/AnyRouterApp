import SwiftUI

/// Things to do or to pack. A tick stays, also after a restart.
struct RichChecklist: View {
    let title: String?
    let checks: [RichCard.Check]
    let source: String?
    let id: String?

    var body: some View {
        let changed = id.map { RichStateStore.shared.rows(of: $0) } ?? []
        let done = checks.indices.filter { checks[$0].isDone != changed.contains($0) }
        RichCardFrame(title: title, subtitle: Self.progress(done.count, of: checks.count), footnote: source) {
            if checks.isEmpty { RichPlaceholderRow() }
            RichRows(items: checks) { index, check in
                RichTickRow(
                    mark: .circle, isOn: done.contains(index), text: check.text, fades: true,
                    action: id == nil ? nil : { toggle(index) })
            }
        }
    }

    private func toggle(_ index: Int) {
        if let id { RichStateStore.shared.toggle(index, of: id) }
    }

    static func progress(_ done: Int, of count: Int) -> String {
        done == count && count > 0 ? String(localized: "All done") : String(localized: "\(done) of \(count)")
    }
}

/// A row that is ticked: one of a checklist, or an option of a choice.
struct RichTickRow: View {
    enum Mark { case circle, square }

    let mark: Mark
    let isOn: Bool
    let text: String
    var detail: String?
    var note: String?
    /// The text steps back once the row is done.
    var fades = false
    /// Nil: the row only shows.
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
        } else {
            label
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: isOn ? "checkmark.\(shape).fill" : shape)
                .imageScale(.large)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).foregroundStyle(isOn && fades ? .secondary : .primary)
                if let note { Text(note).font(.footnote.weight(.semibold)).foregroundStyle(.tint) }
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: ARTheme.controlSize, alignment: .leading)
        .contentShape(.rect)
    }

    private var shape: String { mark == .circle ? "circle" : "square" }
}

import SwiftUI

/// One picker row. Line 1: logo, name and rank. Line 2: price, context, capability symbols and weekly use.
/// Two lines of fixed size, so the list keeps one row height. At accessibility text sizes the row stacks
/// and wraps instead (see `RowLayout`).
struct ModelRowView: View {
    let row: ModelRowModel
    let isCurrent: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 26

    var body: some View {
        let layout = RowLayout.make(typeSize)
        return content(layout)
            .opacity(row.isDimmed ? 0.45 : 1)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("model-row.\(row.id)")
    }

    @ViewBuilder
    private func content(_ layout: RowLayout) -> some View {
        if layout.isStacked {
            stackedRow(layout)
        } else {
            compactRow(layout)
        }
    }

    private func compactRow(_ layout: RowLayout) -> some View {
        HStack(spacing: 12) {
            ModelLogo(brand: row.brand, size: logoSize)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.title).font(.body).lineLimit(layout.titleLineLimit).layoutPriority(1)
                    Spacer(minLength: 0)
                    rankLabel
                }
                // The most informative line that fits, so a narrow row loses the usage first.
                ViewThatFits(in: .horizontal) {
                    detailLine(usage: row.usage?.weeklySummary, layout: layout)
                    detailLine(usage: row.usage?.summary, layout: layout)
                    detailLine(usage: nil, layout: layout)
                }
                if let note = row.note { Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(layout.detailLineLimit) }
            }
            if isCurrent { currentMark }
        }
    }

    private func stackedRow(_ layout: RowLayout) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ModelLogo(brand: row.brand, size: logoSize)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.title).font(.body).lineLimit(layout.titleLineLimit)
                    Spacer(minLength: 0)
                    rankLabel
                }
                VStack(alignment: .leading, spacing: 2) {
                    if row.isFree, let badge = row.details.first { freeBadge(badge) }
                    if !row.detailsAfterBadge.isEmpty { Text(row.detailsAfterBadge).lineLimit(layout.detailLineLimit) }
                    capabilityIcons
                    if let usage = row.usage?.weeklySummary { Text(usage).lineLimit(layout.detailLineLimit) }
                    if let note = row.note { Text(note).lineLimit(layout.detailLineLimit) }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if isCurrent { currentMark }
        }
    }

    /// The standard list checkmark: body size, semibold, the app tint. Left to inherit, it drew about 44 pt and heavy
    /// on the operator's device.
    private var currentMark: some View {
        Image(systemName: "checkmark")
            .font(.body.weight(.semibold))
            .imageScale(.medium)
            .foregroundStyle(.tint)
    }

    @ViewBuilder
    private var rankLabel: some View {
        if let usage = row.usage, let rank = row.rankText {
            Text(rank).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                .accessibilityLabel("Rank \(usage.rank) this week")
        }
    }

    /// The gift and "Free" sit as close as the other inline symbols; a `Label` would reserve its icon column.
    private func freeBadge(_ badge: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "gift").font(.caption2).imageScale(.small)
            Text(badge)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var capabilityIcons: some View {
        if !row.capabilities.isEmpty {
            // Small, tight symbols so they read as part of the line, not as buttons.
            HStack(spacing: 3) {
                ForEach(row.capabilities) { capability in
                    Image(systemName: capability.symbol).accessibilityLabel(capability.title)
                }
            }
            .font(.caption2)
            .imageScale(.small)
        }
    }

    private func detailLine(usage: String?, layout: RowLayout) -> some View {
        HStack(spacing: 6) {
            if row.isFree, let badge = row.details.first { freeBadge(badge) }
            let rest = row.detailsAfterBadge
            // The separator is part of the text after it: on its own, a 4 pt "·" failed the contrast audit
            // (AccessibilityAuditTests.testModelPicker, verify-ui 46175057758).
            if !rest.isEmpty { Text(row.isFree ? "· \(rest)" : rest).lineLimit(layout.detailLineLimit) }
            capabilityIcons
            Spacer(minLength: 0)
            if let usage { Text(usage).lineLimit(layout.detailLineLimit) }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(layout.detailLineLimit)
    }
}

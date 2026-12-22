import Accessibility
import Charts
import SwiftUI

/// Bars or a line, drawn only when every number is there: until then its place is kept, so nothing moves.
struct RichChart: View {
    /// With more points than this the values stay off the marks, and "Show All" lists them.
    static let labelled = 6

    let title: String?
    let graph: RichCard.Graph
    let isWhole: Bool
    let source: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var plotHeight: CGFloat = 160
    @ScaledMetric(relativeTo: .caption) private var barHeight: CGFloat = 34
    @State private var showsAll = false

    var body: some View {
        RichCardFrame(title: title, subtitle: graph.unit, footnote: source) {
            Group {
                if isWhole { chart } else { Color(.tertiarySystemFill) }
            }
            .frame(height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isWhole ? RichCard(title: title, content: .chart(graph)).text : String(localized: "Loading"))
            .accessibilityChartDescriptor(RichChartSound(title: title, graph: graph))
            if isWhole, graph.points.count > Self.labelled { RichShowAll(count: graph.points.count) { showsAll = true } }
        }
        .sheet(isPresented: $showsAll) { RichTablePage(title: title, cells: graph.cells, source: source) }
    }

    @ViewBuilder private var chart: some View {
        if graph.isSideways { sideways } else { upright }
    }

    private var height: CGFloat {
        let plot = min(plotHeight, 260)
        return graph.isSideways ? max(plot, barHeight * CGFloat(graph.points.count)) : plot
    }

    private var showsValues: Bool { graph.points.count <= Self.labelled && !typeSize.isAccessibilitySize }

    /// The points by number, since two can have the same label.
    private var keys: [String] { graph.points.indices.map { String($0) } }

    private var upright: some View {
        Chart(Array(graph.points.enumerated()), id: \.offset) { item in
            let above: AnnotationPosition = item.element.value < 0 ? .bottom : .top
            if graph.style == .bar {
                BarMark(x: .value("Label", String(item.offset)), y: .value("Value", item.element.value))
                    .foregroundStyle(Color.accentColor)
                    .annotation(position: above) { value(item.element) }
            } else {
                LineMark(x: .value("Label", String(item.offset)), y: .value("Value", item.element.value))
                    .foregroundStyle(Color.accentColor)
                if showsValues {
                    PointMark(x: .value("Label", String(item.offset)), y: .value("Value", item.element.value))
                        .foregroundStyle(Color.accentColor)
                        .annotation(position: above) { value(item.element) }
                }
            }
        }
        .chartXScale(domain: keys)
        .chartYScale(domain: .automatic(includesZero: graph.style == .bar))
        .chartYAxis(showsValues ? .hidden : .automatic)
        .chartXAxis {
            AxisMarks(values: keys.filter { (Int($0) ?? 0) % step == 0 }) { mark in
                AxisValueLabel { label(mark) }
            }
        }
    }

    /// Bars from the side, so long names have room.
    private var sideways: some View {
        Chart(Array(graph.points.enumerated()), id: \.offset) { item in
            BarMark(x: .value("Value", item.element.value), y: .value("Label", String(item.offset)))
                .foregroundStyle(Color.accentColor)
                .annotation(position: item.element.value < 0 ? .leading : .trailing) { value(item.element) }
        }
        .chartYScale(domain: keys)
        .chartXAxis(showsValues ? .hidden : .automatic)
        .chartYAxis {
            AxisMarks(position: .leading, values: keys) { mark in
                AxisValueLabel { label(mark) }
            }
        }
    }

    /// Every label up to six, then every second, third, …
    private var step: Int {
        let room = typeSize.isAccessibilitySize ? 3 : Self.labelled
        return max(1, (graph.points.count + room - 1) / room)
    }

    @ViewBuilder private func value(_ point: RichCard.Graph.Point) -> some View {
        if showsValues { Text(graph.text(point.value)).font(.caption).monospacedDigit() }
    }

    @ViewBuilder private func label(_ mark: AxisValue) -> some View {
        if let index = mark.as(String.self).flatMap({ Int($0) }), graph.points.indices.contains(index) {
            Text(graph.points[index].label).font(.caption).lineLimit(2)
        }
    }
}

/// The chart for VoiceOver's audio graph.
private struct RichChartSound: AXChartDescriptorRepresentable {
    let title: String?
    let graph: RichCard.Graph

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = graph.points.map(\.value)
        let x = AXCategoricalDataAxisDescriptor(title: "", categoryOrder: graph.points.map(\.label))
        let y = AXNumericDataAxisDescriptor(
            title: graph.unit ?? "", range: (values.min() ?? 0)...(values.max() ?? 0), gridlinePositions: []) { graph.text($0) }
        let series = AXDataSeriesDescriptor(
            name: title ?? "", isContinuous: graph.style == .line, dataPoints: graph.points.map { AXDataPoint(x: $0.label, y: $0.value) })
        return AXChartDescriptor(title: title, summary: nil, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}

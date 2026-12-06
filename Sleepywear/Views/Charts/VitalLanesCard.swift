import Charts
import SwiftUI

/// One vital drawn as its own row. Rows share a time axis and never a value axis.
struct VitalLane: Identifiable {
    let id: String
    /// Uppercase eyebrow, e.g. `HEART RATE`.
    let title: String
    /// Spoken name, e.g. "Heart rate".
    let name: String
    let unit: String
    let color: Color
    var decimals = 0
    var transform: (Double) -> Double = { $0 }
    let points: [VitalPoint]

    func text(_ value: Double) -> String { String(format: "%.\(decimals)f", transform(value)) }
}

/// Vitals stacked on one time axis, with a crosshair that reads every row at once.
struct VitalLanesCard: View {
    let title: String
    let lanes: [VitalLane]
    let domain: ClosedRange<Date>
    @State private var selected: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(title)
                Spacer()
                Text(selected.map(Format.clock) ?? "Touch and hold to read a time")
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(selected == nil ? Theme.text3 : Theme.text1)
                    .accessibilityHidden(true)
            }
            ForEach(lanes) { lane in
                row(lane, showsAxis: lane.id == lanes.last?.id)
            }
        }
        .cardStyle()
    }

    private func row(_ lane: VitalLane, showsAxis: Bool) -> some View {
        let values = lane.points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.15, 0.5)
        let runs = VitalPoint.runs(lane.points)
        let nearest = selected.flatMap { time in lane.points.min { abs($0.date.timeIntervalSince(time)) < abs($1.date.timeIntervalSince(time)) } }
        let summary = "\(lane.text(low))–\(lane.text(high)) \(lane.unit)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(lane.title, size: 10)
                Spacer()
                Text(nearest.map { "\(lane.text($0.value)) \(lane.unit)" }
                     ?? "avg \(lane.text(values.reduce(0, +) / Double(max(values.count, 1)))) · \(summary)")
                    .font(.mono(11, relativeTo: .caption2))
                    .foregroundStyle(nearest == nil ? Theme.text2 : Theme.text1)
            }
            Chart {
                RectangleMark(xStart: .value("Start", domain.lowerBound), xEnd: .value("End", domain.upperBound),
                              yStart: .value("Lower quartile", VitalPoint.percentile(values, 0.25)),
                              yEnd: .value("Upper quartile", VitalPoint.percentile(values, 0.75)))
                    .foregroundStyle(lane.color.opacity(0.1))
                ForEach(Array(runs.enumerated()), id: \.offset) { run, points in
                    ForEach(points) { point in
                        if points.count == 1 {
                            PointMark(x: .value("Time", point.date), y: .value(lane.name, point.value))
                                .symbolSize(14).foregroundStyle(lane.color)
                        } else {
                            LineMark(x: .value("Time", point.date), y: .value(lane.name, point.value),
                                     series: .value("Run", run))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
                                .foregroundStyle(lane.color)
                        }
                    }
                }
                if let nearest {
                    RuleMark(x: .value("Selected", nearest.date))
                        .foregroundStyle(Theme.text3).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Time", nearest.date), y: .value(lane.name, nearest.value))
                        .symbolSize(36).foregroundStyle(lane.color)
                }
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 2)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                    if showsAxis {
                        AxisValueLabel(format: .dateTime.hour())
                            .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
            }
            .chartXSelection(value: $selected)
            .frame(height: showsAxis ? 84 : 64)
            .accessibilityLabel("\(lane.name) through the night")
            .accessibilityValue(summary)
        }
    }
}

/// A single figure with its label above and unit below; the building block of a vitals row.
struct VitalTile: View {
    let title: String
    let value: String
    let unit: String
    var spokenTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(title, size: 10)
            Text(value).font(.mono(24, weight: .light, relativeTo: .title2)).foregroundStyle(Theme.text1)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
        }
        .cardStyle(radius: 18, vertical: 14, horizontal: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle ?? title.capitalized)
        .accessibilityValue(value == "—" ? "No reading" : "\(value) \(unit)")
    }
}

/// Tiles in rows of three, or stacked one per row at accessibility text sizes.
struct VitalTileGrid<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 3),
                  spacing: 10) { content }
    }
}

/// Tappable day bars under a headline average; the selected day is full strength.
struct DayBarsCard: View {
    struct Bar: Identifiable {
        let day: Date
        let value: Double
        let spoken: String
        var id: Date { day }
    }

    let title: String
    let headline: String
    let bars: [Bar]
    let color: Color
    @Binding var selection: Date

    var body: some View {
        let scale = max(bars.map(\.value).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(title)
                Spacer()
                Text(headline).font(.mono(24, weight: .light, relativeTo: .title2)).foregroundStyle(Theme.text1)
            }
            HStack(alignment: .bottom, spacing: bars.count > 10 ? 3 : 10) {
                ForEach(bars) { bar in
                    let selected = Calendar.current.isDate(bar.day, inSameDayAs: selection)
                    Button {
                        Haptics.tap()
                        selection = bar.day
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(bar.value > 0 ? color.opacity(selected ? 1 : 0.55) : Theme.track)
                                .frame(height: bar.value > 0 ? max(12, 110 * bar.value / scale) : 4)
                                .frame(maxWidth: .infinity, maxHeight: 110, alignment: .bottom)
                            Text(bar.day.formatted(.dateTime.weekday(.narrow)))
                                .font(.mono(10, relativeTo: .caption2))
                                .foregroundStyle(selected ? Theme.text1 : Theme.text3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(bar.day.formatted(.dateTime.weekday(.wide).month().day()))
                    .accessibilityValue(bar.spoken)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .cardStyle()
    }
}

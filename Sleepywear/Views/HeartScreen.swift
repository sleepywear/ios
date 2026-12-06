import Charts
import SwiftUI

struct HeartScreen: View {
    @Environment(RingStore.self) private var store
    @State private var selectedHour: Date?

    var body: some View {
        DataScreen(title: "Heart") {
            let hours = recentHours
            let nights = Array((store.data?.summary.mainNights ?? []).reversed())
            if hours.isEmpty, nights.isEmpty, latest == nil {
                EmptyDataView(title: "No heart data yet", systemImage: "heart",
                              message: "Your ring measures heart rate through the day and night. Sync after wearing it for a while.")
            } else {
                if let latest { latestCard(latest.bpm, at: latest.date) }
                if !hours.isEmpty { dayCard(hours) }
                trendCard("RESTING HEART RATE", name: "Resting heart rate", unit: "bpm", color: Theme.red,
                          points: nights.compactMap { night in night.rhr.map { VitalPoint(date: night.end, value: $0) } })
                trendCard("HRV", name: "Heart rate variability", unit: "ms", color: Theme.cool,
                          points: nights.compactMap { night in night.hrvMs.map { VitalPoint(date: night.end, value: $0) } })
                Text("Resting heart rate is the lowest five-minute average of each night. HRV is the night's average RMSSD. Not a medical device.")
                    .font(.footnote).foregroundStyle(Theme.text3)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var latest: (bpm: Double, date: Date)? {
        guard let hr = store.data?.summary.vitals?.hr, let bpm = hr.latest, let at = hr.atUnix else { return nil }
        return (bpm, Date(timeIntervalSince1970: at))
    }

    /// The 24 hours ending at the newest reading.
    private var recentHours: [HourlyHeart.Hour] {
        guard let hours = store.data?.hourly?.hours, let last = hours.last else { return [] }
        return hours.filter { $0.unix > last.unix - 24 * 3600 }
    }

    private func latestCard(_ bpm: Double, at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("LATEST")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(bpm)).font(.mono(34, weight: .light, relativeTo: .largeTitle)).foregroundStyle(Theme.text1)
                Text("bpm").font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text3)
            }
            Text(date.formatted(.relative(presentation: .named)))
                .font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
        }
        .cardStyle(vertical: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latest heart rate")
        .accessibilityValue("\(Int(bpm.rounded())) beats per minute, \(date.formatted(.relative(presentation: .named)))")
    }

    private func dayCard(_ hours: [HourlyHeart.Hour]) -> some View {
        let low = hours.map(\.low).min() ?? 40, high = hours.map(\.high).max() ?? 100
        let picked = selectedHour.flatMap { time in hours.last { $0.date <= time } }
        let domain = (hours[0].date)...(hours[hours.count - 1].date.addingTimeInterval(3600))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("LAST 24 HOURS")
                Spacer()
                Text(picked.map { "\(Format.number($0.low))–\(Format.number($0.high)) bpm  ·  \($0.date.formatted(.dateTime.hour()))" }
                     ?? "\(Format.number(low))–\(Format.number(high)) bpm")
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(picked == nil ? Theme.text2 : Theme.text1)
            }
            Chart {
                ForEach(hours) { hour in
                    // The band most beats fell in that hour; a flat hour still gets a visible pill.
                    BarMark(x: .value("Hour", hour.date, unit: .hour),
                            yStart: .value("Low", hour.low - 0.75), yEnd: .value("High", hour.high + 0.75), width: .ratio(0.55))
                        .clipShape(Capsule())
                        .foregroundStyle(Theme.red.opacity(picked == nil || picked?.id == hour.id ? 1 : 0.4))
                }
                if let picked {
                    RuleMark(x: .value("Selected", picked.date, unit: .hour))
                        .foregroundStyle(Theme.text3).lineStyle(StrokeStyle(lineWidth: 1))
                        .zIndex(-1)
                }
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: (low - 6)...(high + 6))
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                    AxisValueLabel().font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                    AxisValueLabel(format: .dateTime.hour())
                        .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                }
            }
            .chartXSelection(value: $selectedHour)
            .frame(height: 170)
            .accessibilityLabel("Heart rate range by hour, last 24 hours")
            .accessibilityValue("\(Int(low)) to \(Int(high)) beats per minute")
        }
        .cardStyle()
    }

    private func trendCard(_ title: String, name: String, unit: String, color: Color, points: [VitalPoint]) -> some View {
        let values = points.map(\.value)
        let average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(title)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Format.number(values.last)).font(.mono(24, weight: .light, relativeTo: .title2)).foregroundStyle(Theme.text1)
                        Text(unit).font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                Spacer()
                if let average, values.count > 1 {
                    Text("avg \(Format.number(average)) · \(values.count) nights")
                        .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                }
            }
            if points.count < 2 {
                Text(points.isEmpty ? "Appears after your first night" : "A trend appears after two nights")
                    .font(.subheadline).foregroundStyle(Theme.text2)
            } else {
                Chart {
                    if let average {
                        RuleMark(y: .value("Average", average))
                            .foregroundStyle(Theme.text3).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    ForEach(points) { point in
                        LineMark(x: .value("Night", point.date, unit: .day), y: .value(name, point.value))
                            .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        PointMark(x: .value("Night", point.date, unit: .day), y: .value(name, point.value))
                            .symbolSize(18).foregroundStyle(color)
                    }
                }
                .chartYScale(domain: ((values.min() ?? 0) - 4)...((values.max() ?? 1) + 4))
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                        AxisValueLabel().font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                .frame(height: 120)
                .accessibilityLabel("\(name) by night")
                .accessibilityValue("Latest \(Format.number(values.last)) \(unit), average \(Format.number(average))")
            }
        }
        .cardStyle()
    }
}

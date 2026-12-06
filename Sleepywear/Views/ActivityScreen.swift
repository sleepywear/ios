import Charts
import SwiftUI

struct ActivityScreen: View {
    @Environment(RingStore.self) private var store
    /// nil follows the newest day.
    @State private var picked: Date?

    var body: some View {
        DataScreen(title: "Activity") {
            let days = store.data?.summary.activityDays ?? []
            if let latest = days.last {
                let selection = Binding(get: { picked ?? latest.day }, set: { picked = $0 })
                let day = days.first { Calendar.current.isDate($0.day, inSameDayAs: selection.wrappedValue) } ?? latest
                Text(day.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                    .padding(.leading, 2)
                VitalTileGrid {
                    VitalTile(title: "STEPS", value: (day.totals.steps ?? 0).formatted(.number.precision(.fractionLength(0))),
                              unit: "estimated")
                    VitalTile(title: "ACTIVE", value: (day.totals.activeKcal ?? 0).formatted(.number.precision(.fractionLength(0))), unit: "kcal", spokenTitle: "Active energy")
                    VitalTile(title: "TOTAL", value: (day.totals.totalKcal ?? 0).formatted(.number.precision(.fractionLength(0))), unit: "kcal", spokenTitle: "Total energy")
                }
                if let profile = store.data?.summary.activityProfile?[day.key] {
                    intensityCard(profile, day: day.day, distance: day.totals.distanceM)
                }
                let week = Array(days.suffix(7))
                if week.count > 1 {
                    DayBarsCard(title: "DAILY STEPS",
                                headline: (week.compactMap(\.totals.steps).reduce(0, +) / Double(week.count)).formatted(.number.precision(.fractionLength(0))),
                                bars: week.map { .init(day: $0.day, value: $0.totals.steps ?? 0,
                                                       spoken: "\(Int($0.totals.steps ?? 0)) estimated steps") },
                                color: Theme.green, selection: selection)
                }
                Text("Steps and distance are estimated from how intensely you moved each minute, not counted. Energy uses the profile stored on the ring.")
                    .font(.footnote).foregroundStyle(Theme.text3)
                    .padding(.horizontal, 4)
            } else {
                EmptyDataView(title: "No activity yet", systemImage: "figure.walk",
                              message: "Wear your ring through the day and sync. Movement and energy appear here.")
            }
        }
    }

    /// Effort above rest in each quarter hour of the day.
    private func intensityCard(_ profile: [Double], day: Date, distance: Double?) -> some View {
        let start = Calendar.current.startOfDay(for: day)
        let buckets = profile.enumerated().map { VitalPoint(date: start.addingTimeInterval(Double($0.offset) * 900), value: $0.element) }
        let activeMinutes = profile.filter { $0 >= 1.5 }.count * 15
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("INTENSITY")
                Spacer()
                Text([activeMinutes > 0 ? "\(activeMinutes) min active" : nil, distance.map { Format.distance(meters: $0) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
            }
            Chart(buckets) { bucket in
                BarMark(x: .value("Time", bucket.date, unit: .minute), y: .value("Effort above rest", bucket.value), width: .fixed(2))
                    .foregroundStyle(Theme.green)
            }
            .chartXScale(domain: start...start.addingTimeInterval(24 * 3600))
            .chartYScale(domain: 0...max(buckets.map(\.value).max() ?? 1, 2))
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                    AxisValueLabel(format: .dateTime.hour())
                        .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                }
            }
            .frame(height: 120)
            .accessibilityLabel("Activity intensity through the day")
            .accessibilityValue("\(activeMinutes) active minutes")
        }
        .cardStyle()
    }
}

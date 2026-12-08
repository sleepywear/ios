import SwiftUI

struct ActivityScreen: View {
    @Environment(RingStore.self) private var store
    /// nil follows today.
    @State private var picked: Date?

    var body: some View {
        DataScreen(title: "Activity") {
            let days = store.data?.summary.activityDays ?? []
            let selected = picked ?? Calendar.current.startOfDay(for: .now)
            let day = days.first { Calendar.current.isDate($0.day, inSameDayAs: selected) }
            let isToday = Calendar.current.isDateInToday(selected)
            stepsCard(day?.totals.steps, on: selected, isToday: isToday, empty: days.isEmpty)
            if !days.isEmpty { CrownsCard(title: "CROWN", crowns: [Crowns.steps(on: selected, days: days)]) }
            MetricGrid {
                MetricTile(title: "ACTIVE ENERGY", color: Theme.green, value: Self.count(day?.totals.activeKcal), note: "kcal · estimate")
                MetricTile(title: "TOTAL ENERGY", color: Theme.green, value: Self.count(day?.totals.totalKcal), note: "kcal · estimate")
            }
            IntensityCard(profile: day.flatMap { store.data?.summary.activityProfile?[$0.key] } ?? [],
                          day: selected, isToday: isToday, lastSync: store.snapshot?.lastSync, pairedAt: store.pairedAt,
                          distance: day?.totals.distanceM, counted: day?.totals.activeMinutes)
            WeekStepsCard(days: days, selection: Binding(get: { selected }, set: { picked = $0 }))
        }
    }

    private func stepsCard(_ steps: Double?, on day: Date, isToday: Bool, empty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SwatchEyebrow(isToday ? "STEPS TODAY" : "STEPS · \(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased())",
                              color: Theme.green)
                Spacer()
                EstimateBadge()
            }
            Figure(Self.count(steps)).padding(.top, 8)
            FigureNote(upTo(isToday: isToday)).padding(.top, 4)
            Text(empty ? "Nothing yet. Movement is counted from the moment the ring is paired and arrives with the next sync."
                       : "Estimated from how hard you moved each minute, using the walking pace that goes with that effort (Tudor-Locke 2020). Cycling and other exercise without steps can add some. Rings tend to count 1,000–4,000 more steps a day than a pedometer (Kristiansson 2023).")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .dataCard()
        .accessibilityElement(children: .combine)
    }

    private func upTo(isToday: Bool) -> String {
        guard isToday, let last = store.snapshot?.lastSync, Calendar.current.isDateInToday(last) else { return "steps" }
        return "steps · up to \(Format.clock(last))"
    }

    static func count(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—"
    }
}

/// Effort above rest in each quarter hour of a day.
struct IntensityCard: View {
    let profile: [Double]
    let day: Date
    let isToday: Bool
    let lastSync: Date?
    let pairedAt: Date?
    let distance: Double?
    /// Minutes at 3 METs or more, counted minute by minute; nil falls back to the quarter hours.
    var counted: Int?

    var body: some View {
        let start = Calendar.current.startOfDay(for: day)
        let domain = start...start.addingTimeInterval(24 * 3600)
        // Moderate or vigorous: 3 METs or more (Piercy 2018). A bucket holds the mean effort above rest, MET − 1.
        let activeMinutes = counted ?? profile.filter { $0 >= 2 }.count * 15
        let syncedUpTo = isToday ? lastSync.flatMap { domain.contains($0) ? $0 : nil } : nil
        let paired = pairedAt.flatMap { domain.contains($0) ? $0 : nil }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SwatchEyebrow(isToday ? "INTENSITY · TODAY" : "INTENSITY", color: Theme.green)
                Spacer()
                let summary = [activeMinutes > 0 ? "\(activeMinutes) MIN ACTIVE" : nil, distance.map { Format.distance(meters: $0).uppercased() }]
                    .compactMap { $0 }.joined(separator: " · ")
                if !summary.isEmpty { Eyebrow(summary) }
            }
            Canvas { context, size in
                let scale = TimeScale(domain: domain, x0: 0, x1: size.width)
                let high = max(profile.max() ?? 1, 2)
                for tick in stride(from: 0, to: 24, by: 6) {
                    let x = scale.x(start.addingTimeInterval(Double(tick) * 3600))
                    context.verticalLine(at: max(x, 0.5), from: 0, to: 72, color: Theme.grid)
                    context.draw(ChartText.axis(ChartText.hour(start.addingTimeInterval(Double(tick) * 3600))),
                                 at: CGPoint(x: x + 3, y: 82), anchor: .leading)
                }
                context.horizontalLine(at: 72.5, from: 0, to: size.width, color: Theme.grid)
                let bucket = size.width / 96
                for (index, value) in profile.enumerated() where value > 0 {
                    let height = max(2, 70 * CGFloat(value / high))
                    let rect = CGRect(x: CGFloat(index) * bucket + (bucket - 2.5) / 2, y: 72 - height, width: 2.5, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(Theme.green))
                }
                // Today after the last sync, or a whole past day the ring never reported, has no data yet.
                if let syncedUpTo, isToday {
                    context.hatch(CGRect(x: scale.x(syncedUpTo), y: 0, width: scale.x(min(.now, domain.upperBound)) - scale.x(syncedUpTo), height: 72),
                                  edges: false)
                } else if profile.isEmpty, paired == nil, !isToday, day < .now {
                    context.hatch(CGRect(x: 0, y: 0, width: size.width, height: 72), edges: false)
                }
                let marker = syncedUpTo.map { ("Not synced after \(Format.clock($0))", $0) }
                    ?? paired.map { ("Paired \(Format.clock($0))", $0) }
                if let (label, date) = marker, date < domain.upperBound.addingTimeInterval(-900) {
                    let x = scale.x(date)
                    context.verticalLine(at: x, from: 0, to: 72, color: Theme.text2, dash: [2, 3])
                    let flip = x > size.width - 150
                    context.draw(ChartText.label(label, size: 9), at: CGPoint(x: x + (flip ? -6 : 6), y: 8), anchor: flip ? .trailing : .leading)
                }
            }
            .frame(height: 90)
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel("Activity intensity in 15-minute buckets. Taller bars mean more intense movement.")
            .accessibilityValue(profile.isEmpty ? "No data yet" : "\(activeMinutes) active minutes"
                                + (syncedUpTo.map { ". Data ends at \(Format.clock($0)), the last sync" } ?? ""))
            ChartNote("15-minute buckets. Taller is more intense. Active minutes are minutes at moderate or vigorous effort, 3 METs or more (Piercy 2018).\(syncedUpTo != nil || (profile.isEmpty && !isToday) ? " Hatched: not synced yet." : "")")
                .padding(.top, 6)
        }
        .dataCard()
    }
}

/// Monday to Sunday of the week on screen: a bar per day, today outlined while it is still going.
struct WeekStepsCard: View {
    let days: [(day: Date, key: String, totals: Summary.ActivityDay)]
    @Binding var selection: Date

    private var week: [Date] {
        let calendar = Calendar.current
        guard let start = calendar.dateInterval(of: .weekOfYear, for: selection)?.start else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        let calendar = Calendar.current
        let week = week
        let steps = week.map { date in days.first { calendar.isDate($0.day, inSameDayAs: date) }?.totals.steps }
        let high = max(steps.compactMap { $0 }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SwatchEyebrow(calendar.isDate(selection, equalTo: .now, toGranularity: .weekOfYear) ? "STEPS · THIS WEEK" : "STEPS · WEEK OF \(NightlyTrendChart.dayLabel(week.first ?? selection))",
                              color: Theme.green)
                Spacer()
                EstimateBadge()
            }
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(week.enumerated()), id: \.offset) { index, date in
                    bar(date, steps: steps[index], high: high)
                }
            }
            .frame(height: 114)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.grid).frame(height: 1).padding(.bottom, 26).accessibilityHidden(true)
            }
            .padding(.top, 12)
        }
        .dataCard()
    }

    private func bar(_ date: Date, steps: Double?, high: Double) -> some View {
        let calendar = Calendar.current
        let today = calendar.isDateInToday(date)
        let future = date > .now && !today
        let selected = calendar.isDate(date, inSameDayAs: selection)
        return Button {
            Haptics.tap()
            selection = calendar.startOfDay(for: date)
        } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if let steps {
                    Text(Format.compact(steps)).font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text1)
                        .padding(.bottom, 4)
                    let shape = UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                    Group {
                        if today {
                            shape.strokeBorder(Theme.green, lineWidth: 1.5)
                        } else {
                            shape.fill(Theme.green)
                        }
                    }
                    .frame(width: 22, height: max(4, 74 * steps / high))
                } else if !future {
                    Hatch().frame(width: 22, height: 74)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.mono(10, weight: selected ? .medium : .regular, relativeTo: .caption2))
                    .foregroundStyle(selected ? Theme.text1 : Theme.text2)
                    .padding(.top, 8)
                    .frame(height: 18)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month().day()))
        .accessibilityValue(steps.map { "\(Int($0)) estimated steps\(today ? ", still in progress" : "")" } ?? (future ? "Not yet" : "No data"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

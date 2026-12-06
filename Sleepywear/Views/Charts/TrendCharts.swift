import SwiftUI

/// One calendar night in a trend, with or without a reading.
struct NightSlot: Identifiable {
    let day: Date
    let value: Double?
    var id: Date { day }

    /// The `count` wake dates ending at the newest night, oldest first, with gaps left as nil.
    static func slots(_ nights: [Summary.Night], count: Int, value: (Summary.Night) -> Double?) -> [NightSlot] {
        let calendar = Calendar.current
        let byDay = Dictionary(nights.compactMap { night in Summary.day(night.wakeYmd).map { ($0, night) } },
                               uniquingKeysWith: { first, _ in first })
        guard let newest = byDay.keys.max() else { return [] }
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: newest).map { day in
                NightSlot(day: day, value: byDay[day].flatMap(value))
            }
        }
    }
}

/// A night-by-night line: the middle half of the nights as a band, a dash where a night is missing.
struct NightlyTrendChart: View {
    let slots: [NightSlot]
    let color: Color
    var decimals = 0

    /// Room on the left for the highest and lowest night, which double as the value axis.
    private static let labelColumn: CGFloat = 34

    var body: some View {
        let values = slots.compactMap(\.value)
        Canvas { context, size in
            guard slots.count > 1 else { return }
            let low = values.min() ?? 0, high = values.max() ?? 1
            let pad = max((high - low) * 0.15, 1)
            let y = ValueScale(low: low - pad, high: high + pad, top: 6, bottom: 56)
            let left = Self.labelColumn
            let step = (size.width - left - 6) / CGFloat(slots.count - 1)
            func x(_ index: Int) -> CGFloat { left + CGFloat(index) * step }
            if !values.isEmpty {
                for value in low == high ? [high] : [high, low] {
                    context.horizontalLine(at: y.y(value).rounded() + 0.5, from: left - 4, to: size.width, color: Theme.grid)
                    context.draw(ChartText.axis(Format.number(value, decimals: decimals), color: Theme.text3, size: 9),
                                 at: CGPoint(x: 0, y: y.y(value)), anchor: .leading)
                }
            }
            context.horizontalLine(at: 64.5, from: 0, to: size.width, color: Theme.grid)
            if values.count > 2 {
                let q1 = y.y(VitalPoint.percentile(values, 0.25)), q3 = y.y(VitalPoint.percentile(values, 0.75))
                context.fill(Path(roundedRect: CGRect(x: left - 4, y: q3, width: size.width - left + 4, height: max(q1 - q3, 2)), cornerRadius: 2),
                             with: .color(color.opacity(0.13)))
            }
            var runs: [[CGPoint]] = [[]]
            for (index, slot) in slots.enumerated() {
                if let value = slot.value {
                    runs[runs.count - 1].append(CGPoint(x: x(index), y: y.y(value)))
                } else {
                    if !(runs.last?.isEmpty ?? true) { runs.append([]) }
                    let from = index == 0 ? left - 4 : x(index) - step / 2, to = index == slots.count - 1 ? size.width : x(index) + step / 2
                    context.hatch(CGRect(x: from, y: 0, width: to - from, height: 64), edges: false)
                }
            }
            context.strokeRuns(runs.filter { $0.count > 1 }, color: color)
            for (index, slot) in slots.enumerated() {
                guard let value = slot.value else { continue }
                let point = CGPoint(x: x(index), y: y.y(value))
                if index == slots.count - 1 {
                    context.ringDot(at: point, color: color, radius: 4, width: 2)
                } else {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 2.2, y: point.y - 2.2, width: 4.4, height: 4.4)), with: .color(color))
                }
            }
            if let first = slots.first, let last = slots.last {
                context.draw(ChartText.axis(Self.dayLabel(first.day)), at: CGPoint(x: left - 4, y: 76), anchor: .leading)
                context.draw(ChartText.axis(Self.dayLabel(last.day)), at: CGPoint(x: size.width, y: 76), anchor: .trailing)
            }
        }
        .frame(height: 82)
        .accessibilityElement()
        .accessibilityLabel("Nightly trend, \(slots.first.map { Self.dayLabel($0.day) } ?? "") to \(slots.last.map { Self.dayLabel($0.day) } ?? ""). Nights without data are hatched and the line breaks.")
    }

    static func dayLabel(_ day: Date) -> String {
        day.formatted(.dateTime.month(.abbreviated).day()).uppercased()
    }
}

/// A vital's last nights: the latest figure, then the trend beneath it.
struct NightlyTrendCard: View {
    let title: String
    let color: Color
    let unit: String
    let slots: [NightSlot]
    var decimals = 0

    var body: some View {
        let missing = slots.filter { $0.value == nil }.count
        let latest = slots.last?.value
        VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow(title, color: color)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Figure(Format.number(latest, decimals: decimals), size: 24)
                FigureNote("\(unit) · \(latest == nil ? "no reading last night" : "last night")")
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)
            NightlyTrendChart(slots: slots, color: color, decimals: decimals).padding(.top, 12)
            ChartNote("\(slots.count) nights\(missing > 0 ? " · \(missing) without data, hatched" : "")").padding(.top, 6)
        }
        .dataCard()
    }
}

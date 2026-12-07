import SleepywearCore
import SwiftUI

struct HeartScreen: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        DataScreen(title: "Heart") {
            let hours = store.data?.hourly?.hours ?? []
            let nights = store.data?.summary.mainNights ?? []
            if hours.isEmpty, nights.isEmpty, latest == nil {
                EmptyStateCard(title: "No heart data yet",
                               message: "Your ring measures heart rate through the day and night. Sync after wearing it for a while.")
            } else {
                if let latest { latestCard(latest.bpm, at: latest.date, lastHour: hours.last) }
                if !hours.isEmpty { HeartDayCard(hours: hours, pairedAt: store.pairedAt) }
                if let day = store.data?.day, !day.isEmpty { dayVitals(day, breath: nights.flatMap { $0.points(\.breath) }) }
                PulseWaveCard(waves: store.data?.day.pulseWaves ?? [],
                              measuring: store.measurements?.first { $0.measurement == .cardioPpg }.map { $0.state == .on })
                if nights.isEmpty {
                    trendsPending
                } else {
                    if let night = nights.first {
                        CrownsCard(title: "CROWNS · LAST NIGHT", crowns: [Crowns.hrv(night, in: nights), Crowns.restingHR(night, in: nights)])
                    }
                    // A trend of one or two dots says nothing; until there are three nights, show the last one through the night.
                    if nights.filter({ $0.rhr != nil }).count < 3, let night = nights.first, night.points(\.hr).count > 1 {
                        lastNight(night, lane: VitalLane(id: "hr", title: "HR", name: "Heart rate", unit: "bpm", color: Theme.red, points: night.points(\.hr)),
                                  title: "RESTING HEART RATE", summary: night.rhr.map { "Resting heart rate, the night's lowest, was \(Format.number($0)) bpm." })
                    } else {
                        NightlyTrendCard(title: "RESTING HEART RATE · NIGHTLY", color: Theme.red, unit: "bpm",
                                         slots: NightSlot.slots(nights, count: 14, value: \.rhr))
                    }
                    if nights.filter({ $0.hrvMs != nil }).count < 3, let night = nights.first, night.points(\.hrv).count > 1 {
                        lastNight(night, lane: VitalLane(id: "hrv", title: "HRV", name: "Heart rate variability", unit: "ms", color: Theme.cool, points: night.points(\.hrv)),
                                  title: "HRV", summary: night.hrvMs.map { "The night's HRV was \(Format.number($0)) ms." })
                    } else {
                        NightlyTrendCard(title: "HRV · NIGHTLY", color: Theme.cool, unit: "ms",
                                         slots: NightSlot.slots(nights, count: 14, value: \.hrvMs))
                    }
                }
            }
        }
    }

    private var latest: (bpm: Double, date: Date)? {
        guard let hr = store.data?.summary.vitals?.hr, let bpm = hr.latest, let at = hr.atUnix else { return nil }
        return (bpm, Date(timeIntervalSince1970: at))
    }

    private func latestCard(_ bpm: Double, at date: Date, lastHour: HourlyHeart.Hour?) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                SwatchEyebrow("LATEST · \(Format.clock(date))", color: Theme.red)
                Figure(Format.number(bpm)).padding(.top, 6)
                FigureNote("bpm").padding(.top, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Latest heart rate")
            .accessibilityValue("\(Int(bpm.rounded())) beats per minute at \(Format.clock(date))")
            Spacer(minLength: 8)
            if let lastHour, Date.now.timeIntervalSince(lastHour.date) < 2 * 3600 {
                VStack(alignment: .leading, spacing: 3) {
                    Eyebrow("LAST HOUR")
                    Text("\(Format.number(lastHour.low))–\(Format.number(lastHour.high))")
                        .font(.mono(17, relativeTo: .body)).foregroundStyle(Theme.text1)
                    Text("bpm · low to high").font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .dataCard()
    }

    /// Heart rate, HRV and movement across the last day, awake or asleep; breathing from the nights in it.
    private func dayVitals(_ day: DayVitals, breath: [VitalPoint]) -> some View {
        let times = (day.heartRate + day.hrv + day.spo2 + day.movement).map(\.date)
        let end = times.max() ?? .now
        let start = max(times.min() ?? end, end.addingTimeInterval(-24 * 3600))
        let lanes = [
            VitalLane(id: "hr", title: "HR", name: "Heart rate", unit: "bpm", color: Theme.red, points: day.heartRate),
            VitalLane(id: "hrv", title: "HRV", name: "Heart rate variability", unit: "ms", color: Theme.cool, hatchesGaps: false, points: day.hrv),
            VitalLane(id: "spo2", title: "SpO2", name: "Blood oxygen", unit: "%", color: Theme.violet, hatchesGaps: false, points: day.spo2),
            VitalLane(id: "breath", title: "Breath", name: "Breathing", unit: "br/min", color: Theme.green, decimals: 1, hatchesGaps: false,
                      points: breath.filter { (start...end).contains($0.date) }.sorted { $0.date < $1.date }),
        ]
        .filter { $0.points.count > 1 }
        let units = lanes.map(\.unit).joined(separator: " · ")
        let hrvNote = " HRV, blood oxygen and breathing come in only while you're still, mostly asleep\(day.spo2.isEmpty ? "; blood oxygen also needs switching on under Ring › Measurements" : "")."
        return VitalsTimelineCard(
            title: "VITALS · LAST 24 HOURS", lanes: lanes, movement: day.movement,
            domain: start...max(end, start.addingTimeInterval(3600)),
            note: "\(units.isEmpty ? "" : "\(units). ")Hatched: no data from the ring.\(hrvNote) Movement is seconds moving per 15 minutes, finer when zoomed. Skin temperature is measured while you sleep, so it's on the Sleep tab.")
    }

    /// One night's readings in place of a nightly trend that would be a lone dot.
    private func lastNight(_ night: Summary.Night, lane: VitalLane, title: String, summary: String?) -> some View {
        VitalsTimelineCard(title: "\(title) · LAST NIGHT", lanes: [lane], domain: night.start...night.end,
                           note: "\(summary.map { "\($0) " } ?? "")The nightly trend starts after three nights.")
    }

    private var trendsPending: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("NIGHTLY TRENDS").accessibilityAddTraits(.isHeader)
            RowStack {
                ValueRow("Resting heart rate", value: "— bpm")
                ValueRow("HRV", value: "— ms")
            }
            .padding(.top, 6)
            Text("These start after your first night with the ring, and become a trend line after three.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .dataCard()
    }
}

/// The last 24 hours, one bar per hour spanning that hour's lowest to highest reading.
struct HeartDayCard: View {
    let hours: [HourlyHeart.Hour]
    var pairedAt: Date?
    @State private var scrubX: CGFloat?
    @State private var width: CGFloat = 0

    private struct Slot {
        let start: Date
        let hour: HourlyHeart.Hour?
    }

    /// The 24 clock hours ending with the newest one that has a reading.
    private var slots: [Slot] {
        guard let newest = hours.last?.date else { return [] }
        let byHour = Dictionary(hours.map { ($0.unix, $0) }, uniquingKeysWith: { _, last in last })
        return (0..<24).reversed().map { back in
            let start = newest.addingTimeInterval(Double(-back) * 3600)
            return Slot(start: start, hour: byHour[start.timeIntervalSince1970])
        }
    }

    var body: some View {
        let slots = slots
        let readings = slots.compactMap(\.hour)
        let low = readings.map(\.low).min() ?? 40, high = readings.map(\.high).max() ?? 100
        let step = (width - 11) / 23
        let picked = scrubX.map { Int((($0 - 3) / max(step, 1)).rounded()) }.flatMap { slots.indices.contains($0) ? slots[$0] : nil }
        let since = pairedAt.flatMap { paired in slots.first.map { paired > $0.start ? paired : nil } ?? nil }
        VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow("HEART RATE · LAST 24 HOURS", color: Theme.red)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let picked {
                    Figure(picked.hour.map { "\(Format.number($0.low))–\(Format.number($0.high))" } ?? "—", size: 24)
                    FigureNote("bpm · \(ChartText.hour(picked.start))")
                } else {
                    Figure("\(Format.number(low))–\(Format.number(high))", size: 24)
                    FigureNote(since.map { "bpm · since \(Format.clock($0))" } ?? "bpm · lowest to highest")
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)
            Canvas { context, size in
                draw(in: context, size: size, slots: slots, low: low, high: high, picked: picked?.start, since: since)
            }
            .frame(height: 142)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrubbing($scrubX)
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel("Heart rate range for each hour of the last 24 hours, lowest \(Format.number(low)) to highest \(Format.number(high)) beats per minute. Hours without data are hatched.")
            ChartNote(since == nil ? "One bar per hour. Hatched: no readings that hour." : "The chart fills in as the ring is worn.")
                .padding(.top, 6)
        }
        .dataCard()
    }

    private func draw(in context: GraphicsContext, size: CGSize, slots: [Slot], low: Double, high: Double, picked: Date?, since: Date?) {
        let step = (size.width - 11) / 23
        let y = ValueScale(low: low, high: high, top: 16, bottom: 112)
        for index in stride(from: 0, to: 24, by: 6) {
            let x = index == 0 ? 0.5 : 3 + CGFloat(index) * step - 3
            context.verticalLine(at: x, from: 0, to: 124, color: Theme.grid)
            context.draw(ChartText.axis(ChartText.hour(slots[index].start)), at: CGPoint(x: x + 2.5, y: 136), anchor: .leading)
        }
        context.horizontalLine(at: 124.5, from: 0, to: size.width, color: Theme.grid)
        var lowest: (CGPoint, Double)?, highest: (CGPoint, Double)?
        var beforePairing: [CGFloat] = []
        for (index, slot) in slots.enumerated() {
            let x = 3 + CGFloat(index) * step
            guard let hour = slot.hour else {
                if let since, slot.start.addingTimeInterval(3600) <= since {
                    beforePairing.append(x)
                } else {
                    context.hatch(CGRect(x: x + 4 - step / 2, y: 0, width: step, height: 124), edges: false)
                }
                continue
            }
            let top = y.y(hour.high), bottom = max(y.y(hour.low), top + 8)
            let dimmed = picked != nil && picked != slot.start
            context.fill(Path(roundedRect: CGRect(x: x, y: top, width: 8, height: bottom - top), cornerRadius: 4),
                         with: .color(Theme.red.opacity(dimmed ? 0.35 : 1)))
            if highest == nil || hour.high > highest!.1 { highest = (CGPoint(x: x + 4, y: top), hour.high) }
            if lowest == nil || hour.low < lowest!.1 { lowest = (CGPoint(x: x + 4, y: bottom), hour.low) }
        }
        if let first = beforePairing.first, let last = beforePairing.last, last - first > 120 {
            context.draw(ChartText.label("No data before pairing", size: 10), at: CGPoint(x: (first + last) / 2 + 4, y: 66), anchor: .center)
        }
        if picked == nil {
            if let (point, value) = highest {
                context.drawHaloed(ChartText.axis(Format.number(value), color: Theme.text1), at: CGPoint(x: point.x, y: point.y - 3), anchor: .bottom)
            }
            if let (point, value) = lowest, value != highest?.1 {
                context.drawHaloed(ChartText.axis(Format.number(value), color: Theme.text1), at: CGPoint(x: point.x, y: min(point.y + 3, 110)), anchor: .top)
            }
        }
    }
}

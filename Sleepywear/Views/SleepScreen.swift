import SwiftUI

struct SleepScreen: View {
    enum Range: String, CaseIterable, Identifiable {
        case night = "Night", week = "Week", month = "Month"
        var id: String { rawValue }
        var days: Int { self == .week ? 7 : 30 }
    }

    @Environment(RingStore.self) private var store
    /// `startUnix` of the night on screen; nil follows the newest night.
    @State private var selectedNight: Double?
    @State private var range = Range.night

    private var nights: [Summary.Night] { store.data?.summary.mainNights ?? [] }

    var body: some View {
        DataScreen(title: "Sleep") {
            RangePicker(selection: $range)
            if nights.isEmpty {
                FirstNightView()
            } else if range == .night {
                let night = nights.first { $0.id == selectedNight } ?? nights[0]
                NightPager(nights: nights, selection: $selectedNight)
                NightView(night: night, nights: nights, selectedNight: $selectedNight)
            } else {
                SleepRangeView(nights: nights, days: range.days)
            }
        }
    }
}

/// Night, week or month, as a glass segmented control.
struct RangePicker: View {
    @Binding var selection: SleepScreen.Range
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SleepScreen.Range.allCases) { range in
                let selected = range == selection
                Button {
                    Haptics.tap()
                    selection = range
                } label: {
                    Text(range.rawValue)
                        .font(.footnote.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Theme.text1 : Theme.text2)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(selected ? GlassFill.selected(scheme) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .chromeSurface(Capsule(), interactive: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Range")
    }
}

/// The night on screen, a step to the nights either side, and a menu to jump to any of them.
struct NightPager: View {
    let nights: [Summary.Night]
    @Binding var selection: Double?

    private var index: Int { nights.firstIndex { $0.id == selection } ?? 0 }

    var body: some View {
        let night = nights[index]
        HStack(spacing: 0) {
            step("Previous night", systemImage: "chevron.left", by: 1, enabled: index < nights.count - 1)
            Spacer(minLength: 4)
            Menu {
                Picker("Night", selection: Binding(get: { nights[index].id }, set: { selection = $0 })) {
                    ForEach(nights) { night in
                        Text(Self.span(night)).tag(night.id)
                    }
                }
            } label: {
                Text(Self.span(night)).font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("\(Self.span(night)), choose a night")
            Spacer(minLength: 4)
            step(index == 0 ? "Next night, none yet" : "Next night", systemImage: "chevron.right", by: -1, enabled: index > 0)
        }
    }

    private func step(_ title: String, systemImage: String, by offset: Int, enabled: Bool) -> some View {
        Button {
            Haptics.tap()
            selection = nights[index + offset].id
        } label: {
            Image(systemName: systemImage).font(.system(size: 17, weight: .medium))
                .foregroundStyle(enabled ? Theme.text1 : Theme.text3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    /// `Fri, Dec 4 → Sat, Dec 5`
    static func span(_ night: Summary.Night) -> String {
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        return "\(night.start.formatted(style)) → \(night.end.formatted(style))"
    }
}

/// Everything about one night.
struct NightView: View {
    let night: Summary.Night
    let nights: [Summary.Night]
    @Binding var selectedNight: Double?

    var body: some View {
        let segments = night.stageSegments
        let hasStages = !segments.isEmpty
        let baseline = SkinTemperature.baseline(before: night, in: nights)
        NightSummaryCard(night: night, hasStages: hasStages)
        if hasStages {
            HypnogramCard(segments: segments, domain: night.start...night.end)
        } else {
            StagesMissingCard(night: night)
        }
        tiles(hasStages: hasStages, baseline: baseline)
        let lanes = lanes(baseline: baseline)
        if !lanes.isEmpty {
            NightVitalsCard(lanes: lanes, hidden: hiddenLanes, domain: night.start...night.end)
        }
        MovementCard(points: night.points(\.motion), domain: night.start...night.end)
    }

    private func tiles(hasStages: Bool, baseline: Double?) -> some View {
        let temperature = SkinTemperature.tile(night.skinTemp, baseline: baseline)
        let lowest = night.points(\.hr).min { $0.value < $1.value }
        return MetricGrid {
            MetricTile(title: "RESTING HR", color: Theme.red, value: Format.number(night.rhr),
                       note: lowest.map { "bpm · lowest, \(Format.clock($0.date))" } ?? "bpm · lowest", spokenTitle: "Resting heart rate")
            NavigationLink {
                HRVDetailView(nights: nights, selectedNight: $selectedNight)
            } label: {
                MetricTile(title: "HRV", color: Theme.cool, value: Format.number(night.hrvMs), note: "ms · night average",
                           spokenTitle: "Heart rate variability")
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text3).padding(14).accessibilityHidden(true)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens HRV detail")
            MetricTile(title: "BREATHING", color: Theme.green, value: Format.number(night.breathRate, decimals: 1),
                       note: night.breathRate == nil ? "Not recorded that night" : "breaths/min · average", spokenTitle: "Breathing rate")
            MetricTile(title: "BLOOD OXYGEN", color: Theme.violet, value: Format.number(night.spo2Mean),
                       note: night.spo2Mean == nil ? "Not recorded that night" : "% · night average")
            MetricTile(title: "SKIN TEMP", color: Theme.warm, value: temperature.value, note: temperature.note,
                       spokenTitle: "Skin temperature")
            MetricTile(title: "EFFICIENCY", color: Theme.text2, value: hasStages ? Format.number(night.efficiency) : "—",
                       note: hasStages ? "% of time in bed asleep" : "Needs sleep stages")
        }
    }

    /// Heart rate, HRV, then the rest: the order sleepypod uses everywhere.
    private func lanes(baseline: Double?) -> [VitalLane] {
        let fahrenheit = Locale.current.measurementSystem == .us
        let temperature = night.points(\.temp).map { point in
            let value = baseline.map { point.value - $0 } ?? point.value
            return VitalPoint(date: point.date, value: fahrenheit ? value * 9 / 5 + (baseline == nil ? 32 : 0) : value)
        }
        return [
            VitalLane(id: "hr", title: "HR", name: "Heart rate", unit: "bpm", color: Theme.red, points: night.points(\.hr)),
            VitalLane(id: "hrv", title: "HRV", name: "Heart rate variability", unit: "ms", color: Theme.cool, points: night.points(\.hrv)),
            VitalLane(id: "spo2", title: "SpO2", name: "Blood oxygen", unit: "%", color: Theme.violet, points: night.points(\.spo2)),
            VitalLane(id: "temp", title: "Temp", name: "Skin temperature",
                      unit: (fahrenheit ? "°F" : "°C") + (baseline == nil ? "" : " vs baseline"), color: Theme.warm,
                      decimals: 1, signed: baseline != nil, points: temperature),
        ]
        .filter { $0.points.count > 1 }
    }

    private var hiddenLanes: [String] {
        [("Heart rate", night.points(\.hr)), ("HRV", night.points(\.hrv)), ("Blood oxygen", night.points(\.spo2)), ("Skin temperature", night.points(\.temp))]
            .filter { $0.1.count <= 1 }.map(\.0)
    }
}

enum SkinTemperature {
    /// The median of up to 30 earlier nights; nil until there are three to go on.
    static func baseline(before night: Summary.Night, in nights: [Summary.Night]) -> Double? {
        let earlier = nights.filter { $0.startUnix < night.startUnix }.prefix(30).compactMap(\.skinTemp)
        return earlier.count >= 3 ? VitalPoint.percentile(Array(earlier), 0.5) : nil
    }

    /// The night against the baseline once there is one, otherwise the reading itself.
    static func tile(_ celsius: Double?, baseline: Double?) -> (value: String, note: String) {
        let fahrenheit = Locale.current.measurementSystem == .us
        let unit = fahrenheit ? "°F" : "°C"
        guard let celsius else { return ("—", "\(unit) · not recorded") }
        guard let baseline else {
            return (Format.temperature(celsius: celsius).value, "\(unit) · baseline after 3 nights")
        }
        let delta = (celsius - baseline) * (fahrenheit ? 9 / 5 : 1)
        return ((delta > 0 ? "+" : "") + String(format: "%.1f", delta), "\(unit) vs your baseline")
    }
}

/// Before the first night: what to do tonight, and what is already arriving.
struct FirstNightView: View {
    @Environment(RingStore.self) private var store
    @Environment(\.selectTab) private var selectTab

    var body: some View {
        EmptyStateCard(title: "No nights yet",
                       message: "Wear the ring to sleep tonight. When you wake, open sleepywear and it reads the night straight from the ring.")
        if let hr = store.data?.summary.vitals?.hr, let bpm = hr.latest, let at = hr.atUnix {
            Button { selectTab("heart") } label: {
                HStack(spacing: 12) {
                    Swatch(color: Theme.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Heart rate is already coming in").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                        Text("Latest \(Format.number(bpm)) bpm at \(Format.clock(Date(timeIntervalSince1970: at)))")
                            .font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text3)
                }
                .dataCard()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Heart tab")
        }
        Eyebrow("AFTER YOUR FIRST NIGHT").padding(.top, 8).padding(.leading, 4).accessibilityAddTraits(.isHeader)
        MetricGrid {
            MetricTile(title: "RESTING HR", color: Theme.red, value: "—", note: "bpm · after a night", spokenTitle: "Resting heart rate")
            MetricTile(title: "HRV", color: Theme.cool, value: "—", note: "ms · after a night", spokenTitle: "Heart rate variability")
            MetricTile(title: "BREATHING", color: Theme.green, value: "—", note: "breaths/min", spokenTitle: "Breathing rate")
            MetricTile(title: "BLOOD OXYGEN", color: Theme.violet, value: "—", note: "%")
            MetricTile(title: "SKIN TEMP", color: Theme.warm, value: "—",
                       note: "\(Locale.current.measurementSystem == .us ? "°F" : "°C") · needs a baseline", spokenTitle: "Skin temperature")
            MetricTile(title: "EFFICIENCY", color: Theme.text2, value: "—", note: "% of time in bed")
        }
    }
}

/// A week or a month of nights: time asleep each night, then resting heart rate and HRV across them.
struct SleepRangeView: View {
    let nights: [Summary.Night]
    let days: Int

    var body: some View {
        let slots = NightSlot.slots(nights, count: days) { night in
            Double(night.stageSegments.isEmpty ? night.inBedSeconds : night.asleepSeconds ?? night.inBedSeconds)
        }
        let recorded = slots.compactMap(\.value)
        VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow("TIME ASLEEP · \(days == 7 ? "7" : "30") NIGHTS", color: Theme.indigo)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Figure(recorded.isEmpty ? "—" : Format.duration(Int(recorded.reduce(0, +) / Double(recorded.count))), size: 24)
                FigureNote("average · \(recorded.count) of \(days) nights")
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)
            NightBarsChart(slots: slots, color: Theme.indigo).padding(.top, 12)
            ChartNote("Time asleep, or time in bed on nights without stages. Hatched: no night recorded.").padding(.top, 6)
        }
        .dataCard()
        NightlyTrendCard(title: "RESTING HR · NIGHTLY", color: Theme.red, unit: "bpm",
                         slots: NightSlot.slots(nights, count: days, value: \.rhr))
        NightlyTrendCard(title: "HRV · NIGHTLY", color: Theme.cool, unit: "ms",
                         slots: NightSlot.slots(nights, count: days, value: \.hrvMs))
        NightlyTrendCard(title: "BREATHING · NIGHTLY", color: Theme.green, unit: "breaths/min",
                         slots: NightSlot.slots(nights, count: days, value: \.breathRate), decimals: 1)
    }
}

/// A bar per night, scaled to the longest; a dash for a night with nothing recorded.
struct NightBarsChart: View {
    let slots: [NightSlot]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard !slots.isEmpty else { return }
            let high = max(slots.compactMap(\.value).max() ?? 1, 1)
            let slot = size.width / CGFloat(slots.count)
            let width = min(22, slot * 0.6)
            context.horizontalLine(at: 96.5, from: 0, to: size.width, color: Theme.grid)
            for (index, night) in slots.enumerated() {
                let center = slot * (CGFloat(index) + 0.5)
                if let value = night.value {
                    let height = max(4, 74 * CGFloat(value / high))
                    let rect = CGRect(x: center - width / 2, y: 96 - height, width: width, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: min(5, width / 2)), with: .color(color))
                    if slots.count <= 7 {
                        context.draw(ChartText.axis(Format.hours(Int(value)), color: Theme.text1), at: CGPoint(x: center, y: 96 - height - 8), anchor: .center)
                    }
                } else {
                    context.hatch(CGRect(x: center - slot / 2, y: 22, width: slot, height: 74), edges: false)
                }
                if slots.count <= 7 || index % 7 == 0 || index == slots.count - 1 {
                    let label = slots.count <= 7 ? night.day.formatted(.dateTime.weekday(.abbreviated)).uppercased() : NightlyTrendChart.dayLabel(night.day)
                    context.draw(ChartText.axis(label), at: CGPoint(x: center, y: 108), anchor: .center)
                }
            }
        }
        .frame(height: 114)
        .accessibilityElement()
        .accessibilityLabel("Time asleep each night")
        .accessibilityValue(slots.map { slot in
            "\(slot.day.formatted(.dateTime.weekday(.wide).month().day())): \(slot.value.map { Format.duration(Int($0)) } ?? "no data")"
        }.joined(separator: ", "))
    }
}

/// One vital across a night in depth: its range, its readings against the stages, and its recent nights.
struct HRVDetailView: View {
    let nights: [Summary.Night]
    @Binding var selectedNight: Double?
    @State private var scrubX: CGFloat?
    @State private var width: CGFloat = 0

    var body: some View {
        let night = nights.first { $0.id == selectedNight } ?? nights[0]
        let points = night.points(\.hrv)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SyncStatusBar()
                NightPager(nights: nights, selection: $selectedNight)
                summary(night, points: points)
                if points.count > 1 { throughTheNight(night, points: points) }
                NightlyTrendCard(title: "HRV · LAST 14 NIGHTS", color: Theme.cool, unit: "ms",
                                 slots: NightSlot.slots(nights.filter { $0.startUnix <= night.startUnix }, count: 14, value: \.hrvMs))
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow("ABOUT THIS MEASUREMENT").accessibilityAddTraits(.isHeader)
                    Text("HRV is the variation in time between heartbeats, measured by the ring while you sleep and shown here as RMSSD in milliseconds. sleepywear shows what the ring recorded. It does not interpret it.")
                        .font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .dataCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("HRV")
    }

    private func summary(_ night: Summary.Night, points: [VitalPoint]) -> some View {
        let lowest = points.min { $0.value < $1.value }, highest = points.max { $0.value < $1.value }
        // Readings arrive every few minutes; the usual spacing tells how many the night should have had.
        let gaps = zip(points.dropFirst(), points).map { $0.date.timeIntervalSince($1.date) }.sorted()
        let expected = gaps.isEmpty ? points.count : Int(Double(night.inBedSeconds) / max(gaps[gaps.count / 2], 60))
        return VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow("NIGHT AVERAGE", color: Theme.cool)
            Figure(Format.number(night.hrvMs)).padding(.top, 6)
            FigureNote("ms").padding(.top, 4)
            HStack(alignment: .top, spacing: 0) {
                stat("LOWEST", Format.number(lowest?.value), lowest.map { Format.clock($0.date) } ?? "—")
                stat("HIGHEST", Format.number(highest?.value), highest.map { Format.clock($0.date) } ?? "—")
                stat("READINGS", points.count.formatted(), "\(max(0, expected - points.count)) missing")
            }
            .padding(.top, 16)
        }
        .dataCard()
    }

    private func stat(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Eyebrow(title)
            Text(value).font(.mono(17, relativeTo: .body)).foregroundStyle(Theme.text1)
            Text(note).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func throughTheNight(_ night: Summary.Night, points: [VitalPoint]) -> some View {
        let domain = night.start...night.end
        let segments = night.stageSegments
        let scale = TimeScale(domain: domain, x0: 46, x1: max(width, 47))
        let selected = scrubX.map { scale.date(at: $0) }.flatMap { points.nearest(to: $0, within: 900) }
        let values = points.map(\.value)
        let low = ((values.min() ?? 0) / 10).rounded(.down) * 10, high = ((values.max() ?? 100) / 10).rounded(.up) * 10
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow("THROUGH THE NIGHT").accessibilityAddTraits(.isHeader)
            Canvas { context, size in
                let scale = TimeScale(domain: domain, x0: 46, x1: size.width)
                let chartBottom: CGFloat = 148
                let y = ValueScale(low: low, high: high, top: 4, bottom: chartBottom)
                let stripTop: CGFloat = 160, axis: CGFloat = segments.isEmpty ? chartBottom + 18 : 208
                for tick in scale.ticks(everyHours: 2) {
                    context.verticalLine(at: scale.x(tick), from: 0, to: axis - 10, color: Theme.grid)
                    context.draw(ChartText.axis(ChartText.hour(tick)), at: CGPoint(x: scale.x(tick), y: axis), anchor: .center)
                }
                for value in [low, (low + high) / 2, high] {
                    context.horizontalLine(at: y.y(value), from: 46, to: size.width, color: Theme.grid)
                    context.draw(ChartText.axis(Format.number(value)), at: CGPoint(x: 0, y: y.y(value)), anchor: .leading)
                }
                let q1 = y.y(VitalPoint.percentile(values, 0.25)), q3 = y.y(VitalPoint.percentile(values, 0.75))
                context.fill(Path(roundedRect: CGRect(x: 46, y: q3, width: size.width - 46, height: max(q1 - q3, 2)), cornerRadius: 2),
                             with: .color(Theme.cool.opacity(0.13)))
                context.hatchGaps(VitalPoint.gaps(points, in: domain), scale: scale, top: 0, bottom: chartBottom)
                context.strokeRuns(VitalPoint.runs(points).map { $0.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) } },
                                   color: Theme.cool, width: 1.6)
                if !segments.isEmpty {
                    context.draw(ChartText.label("Stage", size: 10), at: CGPoint(x: 0, y: stripTop + 19), anchor: .leading)
                    StageDrawing.draw(segments, in: context, scale: scale, top: stripTop, laneGap: 10, barHeight: 8, radius: 2)
                }
                if let selected {
                    let point = CGPoint(x: scale.x(selected.date), y: y.y(selected.value))
                    context.verticalLine(at: point.x, from: 0, to: axis - 10, color: Theme.text2)
                    context.ringDot(at: point, color: Theme.cool, radius: 3.5, width: 1.8)
                    let flip = point.x > size.width - 90
                    context.drawHaloed(ChartText.axis("\(Format.number(selected.value)) · \(Format.clock(selected.date))", color: Theme.text1, size: 11),
                                       at: CGPoint(x: point.x + (flip ? -8 : 8), y: 8), anchor: flip ? .trailing : .leading)
                }
            }
            .frame(height: segments.isEmpty ? 172 : 216)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrubbing($scrubX)
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel("HRV through the night in milliseconds\(segments.isEmpty ? "" : " with sleep stages beneath on the same time axis")")
            .accessibilityValue(selected.map { "At \(Format.clock($0.date)): \(Format.number($0.value)) milliseconds" }
                                ?? "\(Format.number(values.min())) to \(Format.number(values.max())) milliseconds")
            ChartNote("Band: middle 50% of this night’s readings. Hatched: no data from the ring.").padding(.top, 8)
        }
        .dataCard()
    }
}

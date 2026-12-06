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
            VitalsTimelineCard(title: "VITALS THROUGH THE NIGHT", lanes: lanes, domain: night.start...night.end, note: vitalsNote(lanes))
        }
        MovementCard(points: night.points(\.motion), domain: night.start...night.end)
    }

    private func tiles(hasStages: Bool, baseline: Double?) -> some View {
        let temperature = SkinTemperature.tile(night.skinTemp, baseline: baseline)
        let lowest = night.points(\.hr).min { $0.value < $1.value }
        return MetricGrid {
            detailLink(.restingHeartRate) {
                MetricTile(title: "RESTING HR", color: Theme.red, value: Format.number(night.rhr),
                           note: lowest.map { "bpm · lowest, \(Format.clock($0.date))" } ?? "bpm · lowest", spokenTitle: "Resting heart rate")
            }
            detailLink(.hrv) {
                MetricTile(title: "HRV", color: Theme.cool, value: Format.number(night.hrvMs), note: "ms · night average",
                           spokenTitle: "Heart rate variability")
            }
            detailLink(.breathing) {
                MetricTile(title: "BREATHING", color: Theme.green, value: Format.number(night.breathRate, decimals: 1),
                           note: night.breathRate == nil ? "Not recorded that night" : "breaths/min · average", spokenTitle: "Breathing rate")
            }
            detailLink(.bloodOxygen) {
                MetricTile(title: "BLOOD OXYGEN", color: Theme.violet, value: Format.number(night.spo2Mean),
                           note: night.spo2Mean == nil ? "Not recorded that night" : "% · night average")
            }
            detailLink(.skinTemperature) {
                MetricTile(title: "SKIN TEMP", color: Theme.warm, value: temperature.value, note: temperature.note,
                           spokenTitle: "Skin temperature")
            }
            MetricTile(title: "EFFICIENCY", color: Theme.text2, value: hasStages ? Format.number(night.efficiency) : "—",
                       note: hasStages ? "% of time in bed asleep" : "Needs sleep stages")
        }
    }

    private func detailLink<Label: View>(_ vital: Vital, @ViewBuilder label: () -> Label) -> some View {
        NavigationLink {
            VitalDetailView(vital: vital, nights: nights, selectedNight: $selectedNight)
        } label: {
            label().overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text3).padding(14).accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens \(vital.name) detail")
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

    private func vitalsNote(_ lanes: [VitalLane]) -> String {
        let hidden = [("Heart rate", night.points(\.hr)), ("HRV", night.points(\.hrv)), ("Blood oxygen", night.points(\.spo2)),
                      ("Skin temperature", night.points(\.temp))]
            .filter { $0.1.count <= 1 }.map(\.0)
        let units = lanes.map(\.unit).joined(separator: " · ")
        let missing = hidden.isEmpty ? "Band: middle 50% of the night. Hatched: no data from the ring."
            : "\(hidden.joined(separator: " and ")) \(hidden.count == 1 ? "wasn't" : "weren't") recorded, so \(hidden.count == 1 ? "its row is" : "their rows are") hidden."
        return "\(units). \(missing)"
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

/// The vitals a night tile can open in depth.
enum Vital: String, Identifiable {
    case restingHeartRate, hrv, breathing, bloodOxygen, skinTemperature
    var id: String { rawValue }

    var name: String {
        switch self {
        case .restingHeartRate: "Heart rate"
        case .hrv: "HRV"
        case .breathing: "Breathing"
        case .bloodOxygen: "Blood oxygen"
        case .skinTemperature: "Skin temperature"
        }
    }

    var color: Color {
        switch self {
        case .restingHeartRate: Theme.red
        case .hrv: Theme.cool
        case .breathing: Theme.green
        case .bloodOxygen: Theme.violet
        case .skinTemperature: Theme.warm
        }
    }

    private static var fahrenheit: Bool { Locale.current.measurementSystem == .us }

    var unit: String {
        switch self {
        case .restingHeartRate: "bpm"
        case .hrv: "ms"
        case .breathing: "breaths/min"
        case .bloodOxygen: "%"
        case .skinTemperature: Self.fahrenheit ? "°F" : "°C"
        }
    }

    var decimals: Int { self == .breathing || self == .skinTemperature ? 1 : 0 }

    /// The night's headline figure and what it is.
    var headline: String {
        switch self {
        case .restingHeartRate: "RESTING · LOWEST 5 MIN"
        case .skinTemperature: "NIGHT · RING'S ESTIMATE"
        default: "NIGHT AVERAGE"
        }
    }

    func nightly(_ night: Summary.Night) -> Double? {
        switch self {
        case .restingHeartRate: night.rhr
        case .hrv: night.hrvMs
        case .breathing: night.breathRate
        case .bloodOxygen: night.spo2Mean
        case .skinTemperature: night.skinTemp.map(convert)
        }
    }

    /// The readings through the night; breathing arrives as one figure a night, so it has none.
    func points(_ night: Summary.Night) -> [VitalPoint] {
        let points: [VitalPoint] = switch self {
        case .restingHeartRate: night.points(\.hr)
        case .hrv: night.points(\.hrv)
        case .breathing: []
        case .bloodOxygen: night.points(\.spo2)
        case .skinTemperature: night.points(\.temp)
        }
        return self == .skinTemperature ? points.map { VitalPoint(date: $0.date, value: convert($0.value)) } : points
    }

    private func convert(_ celsius: Double) -> Double {
        Self.fahrenheit ? celsius * 9 / 5 + 32 : celsius
    }

    var about: String {
        let closing = " sleepywear shows what the ring recorded. It does not interpret it."
        return switch self {
        case .restingHeartRate:
            "Heart rate from the ring's optical sensor, in beats per minute. Resting heart rate is the night's lowest five-minute average." + closing
        case .hrv:
            "HRV is the variation in time between heartbeats, measured by the ring while you sleep and shown here as RMSSD in milliseconds." + closing
        case .breathing:
            "Breaths per minute, estimated by the ring from the stretches it scored as sleep. It reports one figure a night, so there is no curve to draw." + closing
        case .bloodOxygen:
            "Blood oxygen saturation, read by the ring's red and infrared lights while you sleep, as a percentage. It is only measured when blood oxygen is switched on for the ring." + closing
        case .skinTemperature:
            "Skin temperature at the finger, read by the ring through the night. It moves with the room and your bedding, so the change against your own baseline means more than the figure itself." + closing
        }
    }
}

/// One vital across a night in depth: its range, its readings against the stages, and its recent nights.
struct VitalDetailView: View {
    let vital: Vital
    let nights: [Summary.Night]
    @Binding var selectedNight: Double?
    @State private var scrubX: CGFloat?
    @State private var width: CGFloat = 0
    @State private var zoom = ChartZoom()

    var body: some View {
        let night = nights.first { $0.id == selectedNight } ?? nights[0]
        let points = vital.points(night)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SyncStatusBar()
                NightPager(nights: nights, selection: $selectedNight)
                summary(night, points: points)
                if points.count > 1 { throughTheNight(night, points: points) }
                NightlyTrendCard(title: "\(vital.name.uppercased()) · LAST 14 NIGHTS", color: vital.color, unit: vital.unit,
                                 slots: NightSlot.slots(nights.filter { $0.startUnix <= night.startUnix }, count: 14, value: vital.nightly),
                                 decimals: vital.decimals)
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow("ABOUT THIS MEASUREMENT").accessibilityAddTraits(.isHeader)
                    Text(vital.about)
                        .font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .dataCard()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle(vital.name)
        .onChange(of: selectedNight) { zoom = ChartZoom(); scrubX = nil }
    }

    private func text(_ value: Double?) -> String { Format.number(value, decimals: vital.decimals) }

    private func summary(_ night: Summary.Night, points: [VitalPoint]) -> some View {
        let lowest = points.min { $0.value < $1.value }, highest = points.max { $0.value < $1.value }
        // Readings arrive every few minutes; the usual spacing tells how many the night should have had.
        let gaps = zip(points.dropFirst(), points).map { $0.date.timeIntervalSince($1.date) }.sorted()
        let expected = gaps.isEmpty ? points.count : Int(Double(night.inBedSeconds) / max(gaps[gaps.count / 2], 60))
        return VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow(vital.headline, color: vital.color)
            Figure(text(vital.nightly(night))).padding(.top, 6)
            FigureNote(vital.nightly(night) == nil ? "\(vital.unit) · not recorded that night" : vital.unit).padding(.top, 4)
            if !points.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    stat("LOWEST", text(lowest?.value), lowest.map { Format.clock($0.date) } ?? "—")
                    stat("HIGHEST", text(highest?.value), highest.map { Format.clock($0.date) } ?? "—")
                    stat("READINGS", points.count.formatted(), "\(max(0, expected - points.count)) missing")
                }
                .padding(.top, 16)
            }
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
        let visible = zoom.visible(domain)
        let segments = night.stageSegments
        let scale = TimeScale(domain: visible, x0: 46, x1: max(width, 47))
        let selected = scrubX.map { scale.date(at: $0) }.flatMap { points.nearest(to: $0, within: 900) }
        let values = points.map(\.value)
        let range = Self.niceRange(values)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Eyebrow("THROUGH THE NIGHT").accessibilityAddTraits(.isHeader)
                Spacer()
                ZoomResetButton(zoom: $zoom)
            }
            .frame(minHeight: 28)
            Canvas { context, size in
                let scale = TimeScale(domain: visible, x0: 46, x1: size.width)
                let chartBottom: CGFloat = 148
                let y = ValueScale(low: range.low, high: range.high, top: 4, bottom: chartBottom)
                let stripTop: CGFloat = 160, axis: CGFloat = segments.isEmpty ? chartBottom + 18 : 208
                let ticks = scale.ticks(target: zoom.isZoomed ? 3 : 4)
                for tick in ticks.dates {
                    context.verticalLine(at: scale.x(tick), from: 0, to: axis - 10, color: Theme.grid)
                    context.draw(ChartText.axis(ChartText.tick(tick, minutes: ticks.minutes)), at: CGPoint(x: scale.x(tick), y: axis), anchor: .center)
                }
                for value in [range.low, (range.low + range.high) / 2, range.high] {
                    context.horizontalLine(at: y.y(value), from: 46, to: size.width, color: Theme.grid)
                    context.draw(ChartText.axis(text(value)), at: CGPoint(x: 0, y: y.y(value)), anchor: .leading)
                }
                let q1 = y.y(VitalPoint.percentile(values, 0.25)), q3 = y.y(VitalPoint.percentile(values, 0.75))
                context.fill(Path(roundedRect: CGRect(x: 46, y: q3, width: size.width - 46, height: max(q1 - q3, 2)), cornerRadius: 2),
                             with: .color(vital.color.opacity(0.13)))
                var plot = context
                plot.clip(to: Path(CGRect(x: 46, y: 0, width: size.width - 46, height: size.height)))
                plot.hatchGaps(VitalPoint.gaps(points, in: domain), scale: scale, top: 0, bottom: chartBottom)
                plot.strokeRuns(VitalPoint.runs(points).map { $0.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) } },
                                color: vital.color, width: 1.6)
                if !segments.isEmpty {
                    context.draw(ChartText.label("Stage", size: 10), at: CGPoint(x: 0, y: stripTop + 19), anchor: .leading)
                    StageDrawing.draw(segments, in: plot, scale: scale, top: stripTop, laneGap: 10, barHeight: 8, radius: 2)
                }
                if let selected {
                    let point = CGPoint(x: scale.x(selected.date), y: y.y(selected.value))
                    context.verticalLine(at: point.x, from: 0, to: axis - 10, color: Theme.text2)
                    context.ringDot(at: point, color: vital.color, radius: 3.5, width: 1.8)
                    let flip = point.x > size.width - 90
                    context.drawHaloed(ChartText.axis("\(text(selected.value)) · \(Format.clock(selected.date))", color: Theme.text1, size: 11),
                                       at: CGPoint(x: point.x + (flip ? -8 : 8), y: 8), anchor: flip ? .trailing : .leading)
                }
            }
            .frame(height: segments.isEmpty ? 172 : 216)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrubbing($scrubX)
            .chartZooming($zoom, plotX: 46, plotWidth: width - 46, panEnabled: scrubX == nil)
            .padding(.top, 8)
            .accessibilityElement()
            .accessibilityLabel("\(vital.name) through the night in \(vital.unit)\(segments.isEmpty ? "" : ", with sleep stages beneath on the same time axis")")
            .accessibilityValue(selected.map { "At \(Format.clock($0.date)): \(text($0.value)) \(vital.unit)" }
                                ?? "\(text(values.min())) to \(text(values.max())) \(vital.unit)")
            .accessibilityZoomAction { action in
                withAnimation(.smooth) {
                    zoom.scale = min(max(zoom.scale * (action.direction == .zoomIn ? 2 : 0.5), 1), ChartZoom.maxScale)
                    zoom.center = zoom.clampedCenter
                }
            }
            ChartNote("Band: middle 50% of this night’s readings. Hatched: no data from the ring. Pinch to zoom.").padding(.top, 8)
        }
        .dataCard()
    }

    /// Round gridline values that bracket the readings: tens for heart rate, tenths for temperature.
    static func niceRange(_ values: [Double]) -> (low: Double, high: Double) {
        let low = values.min() ?? 0, high = values.max() ?? 1
        let step: Double = high - low > 30 ? 10 : high - low > 6 ? 2 : high - low > 1.5 ? 0.5 : 0.1
        let nicelow = (low / step).rounded(.down) * step, nicehigh = (high / step).rounded(.up) * step
        return nicehigh > nicelow ? (nicelow, nicehigh) : (nicelow - step, nicehigh + step)
    }
}

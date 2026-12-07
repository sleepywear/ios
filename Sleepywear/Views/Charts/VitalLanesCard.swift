import SwiftUI

/// One vital drawn as its own row. Rows share a time axis and never a value axis.
struct VitalLane: Identifiable {
    let id: String
    /// Short uppercase label drawn in the row, e.g. `HR`.
    let title: String
    /// Spoken name, e.g. "Heart rate".
    let name: String
    let unit: String
    let color: Color
    var decimals = 0
    /// Prefix positive values with `+` (deviations from a baseline).
    var signed = false
    /// False for a vital the ring only records some of the time (HRV while still), so its quiet stretches aren't failures.
    var hatchesGaps = true
    let points: [VitalPoint]

    func text(_ value: Double) -> String {
        let number = String(format: "%.\(decimals)f", value)
        return signed && value > 0 ? "+\(number)" : number
    }
}

/// Vitals stacked on one time axis, with a crosshair that reads every row at once.
/// Pinch to zoom into a stretch of it; drag sideways to move along once zoomed.
struct VitalsTimelineCard: View {
    let title: String
    let lanes: [VitalLane]
    /// Movement as a binned area in a last row, on the same axis.
    var movement: [VitalPoint] = []
    let domain: ClosedRange<Date>
    let note: String
    @State private var scrubX: CGFloat?
    @State private var width: CGFloat = 0
    @State private var zoom = ChartZoom()

    private static let laneHeight: CGFloat = 52
    private static let movementHeight: CGFloat = 40
    private static let labelColumn: CGFloat = 54

    private var height: CGFloat {
        36 + CGFloat(lanes.count) * Self.laneHeight + (movement.isEmpty ? 0 : Self.movementHeight)
    }

    var body: some View {
        let visible = zoom.visible(domain)
        let scale = TimeScale(domain: visible, x0: Self.labelColumn, x1: max(width, Self.labelColumn + 1))
        let selected = scrubX.map { scale.date(at: $0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Eyebrow(title).accessibilityAddTraits(.isHeader)
                Spacer()
                ZoomResetButton(zoom: $zoom)
                Eyebrow(selected.map(Format.clock) ?? (zoom.isZoomed ? "" : "PINCH · DRAG TO READ"),
                        color: selected == nil ? Theme.text2 : Theme.text1)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 28)
            Canvas { context, size in
                draw(in: context, size: size, scale: TimeScale(domain: visible, x0: Self.labelColumn, x1: size.width), selected: selected)
            }
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrubbing($scrubX)
            .chartZooming($zoom, plotX: Self.labelColumn, plotWidth: width - Self.labelColumn, panEnabled: scrubX == nil)
            .padding(.top, 8)
            .accessibilityElement()
            .accessibilityLabel("\(title.capitalized), \(Format.clock(visible.lowerBound)) to \(Format.clock(visible.upperBound)). Lines break where the ring has no data.")
            .accessibilityValue(lanes.map { lane in
                let values = lane.points.map(\.value)
                return "\(lane.name) \(lane.text(values.min() ?? 0)) to \(lane.text(values.max() ?? 0)) \(lane.unit)"
            }.joined(separator: ". "))
            .accessibilityZoomAction { action in
                withAnimation(.smooth) {
                    zoom.scale = min(max(zoom.scale * (action.direction == .zoomIn ? 2 : 0.5), 1), ChartZoom.maxScale)
                    zoom.center = zoom.clampedCenter
                }
            }
            ChartNote(note).padding(.top, 8)
        }
        .dataCard()
    }

    private func draw(in context: GraphicsContext, size: CGSize, scale: TimeScale, selected: Date?) {
        let lanesBottom = 18 + CGFloat(lanes.count) * Self.laneHeight
        let bottom = lanesBottom + (movement.isEmpty ? 0 : Self.movementHeight)
        let ticks = scale.ticks(target: zoom.isZoomed ? 3 : 4)
        for tick in ticks.dates {
            context.verticalLine(at: scale.x(tick), from: 18, to: bottom, color: Theme.grid)
            context.draw(ChartText.axis(ChartText.tick(tick, minutes: ticks.minutes)), at: CGPoint(x: scale.x(tick), y: bottom + 10), anchor: .center)
        }
        var plot = context
        plot.clip(to: Path(CGRect(x: Self.labelColumn, y: 0, width: size.width - Self.labelColumn, height: size.height)))
        let flip = (selected.map(scale.x) ?? 0) > size.width - 56
        for (index, lane) in lanes.enumerated() {
            let top = 18 + CGFloat(index) * Self.laneHeight
            let values = lane.points.map(\.value)
            let low = values.min() ?? 0, high = values.max() ?? 1
            let pad = max((high - low) * 0.12, 0.5)
            let y = ValueScale(low: low - pad, high: high + pad, top: top + 6, bottom: top + Self.laneHeight - 6)
            if values.count > 2 {
                let q1 = y.y(VitalPoint.percentile(values, 0.25)), q3 = y.y(VitalPoint.percentile(values, 0.75))
                let band = CGRect(x: Self.labelColumn, y: q3, width: size.width - Self.labelColumn, height: max(q1 - q3, 2))
                context.fill(Path(roundedRect: band, cornerRadius: 2), with: .color(lane.color.opacity(0.13)))
            }
            if lane.hatchesGaps {
                plot.hatchGaps(VitalPoint.gaps(lane.points, in: domain), scale: scale, top: top + 2, bottom: top + Self.laneHeight - 2)
            }
            plot.strokeRuns(VitalPoint.runs(lane.points).map { $0.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) } },
                            color: lane.color)
            context.draw(ChartText.label(lane.title), at: CGPoint(x: 0, y: top + 9), anchor: .leading)
            // Each row scales to its own range, so print the range: the values are readable without scrubbing.
            if let low = values.min(), let high = values.max() {
                context.draw(ChartText.axis(low == high ? lane.text(low) : "\(lane.text(low))–\(lane.text(high))", color: Theme.text3, size: 9),
                             at: CGPoint(x: 0, y: top + 24), anchor: .leading)
            }
            if let selected, let nearest = lane.points.nearest(to: selected, within: 900) {
                let point = CGPoint(x: scale.x(nearest.date), y: y.y(nearest.value))
                plot.ringDot(at: point, color: lane.color)
                context.drawHaloed(ChartText.axis(lane.text(nearest.value), color: Theme.text1, size: 11),
                                   at: CGPoint(x: scale.x(selected) + (flip ? -7 : 7), y: top + 9), anchor: flip ? .trailing : .leading)
            }
        }
        if !movement.isEmpty {
            // One 30-second window per bar is a comb at this width, so sum the windows into bins
            // and draw the day's shape as an area that stops where the ring had no readings.
            let bin = Self.movementBin(for: scale.domain.upperBound.timeIntervalSince(scale.domain.lowerBound))
            // The ring only reports windows with movement in them, so a quiet bin is still, not
            // missing, wherever the other rows show the ring was on: the same runs they hatch between.
            let worn = lanes.flatMap { VitalPoint.runs($0.points) }.compactMap { run -> ClosedRange<Date>? in
                guard let first = run.first, let last = run.last else { return nil }
                return first.date...last.date
            }
            let runs = Self.movementRuns(movement, worn: worn, bin: bin)
            let high = max(runs.joined().map(\.value).max() ?? 1, 1)
            let y = ValueScale(low: 0, high: high, top: bottom - Self.movementHeight + 6, bottom: bottom)
            context.draw(ChartText.label("Move"), at: CGPoint(x: 0, y: lanesBottom + 26), anchor: .leading)
            var outlines: [[CGPoint]] = []
            for run in runs {
                guard let first = run.first, let last = run.last else { continue }
                // Points sit mid-bin; carry each end out to its bin's edge so a lone bin still has width.
                let outline = [CGPoint(x: scale.x(first.date.addingTimeInterval(-bin / 2)), y: y.y(first.value))]
                    + run.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) }
                    + [CGPoint(x: scale.x(last.date.addingTimeInterval(bin / 2)), y: y.y(last.value))]
                var area = Path()
                area.move(to: CGPoint(x: outline[0].x, y: bottom))
                outline.forEach { area.addLine(to: $0) }
                area.addLine(to: CGPoint(x: outline[outline.count - 1].x, y: bottom))
                area.closeSubpath()
                plot.fill(area, with: .color(Theme.amber.opacity(0.3)))
                outlines.append(outline)
            }
            plot.strokeRuns(outlines, color: Theme.amber, width: 1.5)
        }
        if let selected {
            context.verticalLine(at: scale.x(selected), from: 16, to: bottom, color: Theme.text2)
        }
    }

    /// About a 96th of the visible span, on a clock-friendly step: 15 minutes across a whole day,
    /// down to a minute when zoomed in, where the ring's own windows show through again.
    static func movementBin(for span: TimeInterval) -> TimeInterval {
        [900, 600, 300, 120, 60].first { $0 <= span / 96 } ?? 60
    }

    /// Seconds of movement summed into clock-aligned bins, each dated at its middle. Bins inside a
    /// `worn` stretch with no movement count as zero; the rest are split off, so the area never
    /// bridges a stretch the ring was off.
    static func movementRuns(_ points: [VitalPoint], worn: [ClosedRange<Date>], bin: TimeInterval) -> [[VitalPoint]] {
        var sums = Dictionary(grouping: points) { ($0.date.timeIntervalSince1970 / bin).rounded(.down) }
            .mapValues { $0.reduce(0) { $0 + $1.value } }
        for stretch in worn {
            let first = (stretch.lowerBound.timeIntervalSince1970 / bin).rounded(.down)
            let last = (stretch.upperBound.timeIntervalSince1970 / bin).rounded(.down)
            for index in stride(from: first, through: last, by: 1) where sums[index] == nil { sums[index] = 0 }
        }
        var runs: [[VitalPoint]] = []
        var previous: Double?
        for (index, seconds) in sums.sorted(by: { $0.key < $1.key }) {
            if previous.map({ index - $0 > 1 }) ?? true { runs.append([]) }
            runs[runs.count - 1].append(VitalPoint(date: Date(timeIntervalSince1970: (index + 0.5) * bin), value: seconds))
            previous = index
        }
        return runs
    }
}

extension [VitalPoint] {
    /// The reading closest to a time, if one lies within `tolerance` seconds of it.
    func nearest(to date: Date, within tolerance: TimeInterval) -> VitalPoint? {
        guard let point = self.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }),
              abs(point.date.timeIntervalSince(date)) <= tolerance else { return nil }
        return point
    }
}

/// Seconds of movement in each stretch of the night. Pinch to zoom.
struct MovementCard: View {
    let points: [VitalPoint]
    let domain: ClosedRange<Date>
    @State private var zoom = ChartZoom()
    @State private var width: CGFloat = 0

    var body: some View {
        let restless = Self.restlessStretches(points)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Eyebrow("MOVEMENT").accessibilityAddTraits(.isHeader)
                Spacer()
                ZoomResetButton(zoom: $zoom)
                if !points.isEmpty {
                    Eyebrow("\(restless) RESTLESS \(restless == 1 ? "STRETCH" : "STRETCHES")")
                }
            }
            .frame(minHeight: 28)
            if points.isEmpty {
                Text("No movement recorded for this night").font(.subheadline).foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            } else {
                let high = Swift.max(points.map(\.value).max() ?? 1, 1)
                let visible = zoom.visible(domain)
                Canvas { context, size in
                    let scale = TimeScale(domain: visible, x0: 46, x1: size.width)
                    let ticks = scale.ticks(target: zoom.isZoomed ? 3 : 4)
                    for tick in ticks.dates {
                        context.verticalLine(at: scale.x(tick), from: 0, to: 40, color: Theme.grid)
                        context.draw(ChartText.axis(ChartText.tick(tick, minutes: ticks.minutes)), at: CGPoint(x: scale.x(tick), y: 50), anchor: .center)
                    }
                    context.draw(ChartText.label("Move"), at: CGPoint(x: 0, y: 32), anchor: .leading)
                    var plot = context
                    plot.clip(to: Path(CGRect(x: 46, y: 0, width: size.width - 46, height: size.height)))
                    let barWidth = Swift.max(1.5, Swift.min(4, 1.7 * zoom.scale))
                    for point in points where point.value > 0 {
                        let height = Swift.max(1, 38 * point.value / high)
                        let rect = CGRect(x: scale.x(point.date), y: 40 - height, width: barWidth, height: height)
                        plot.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(Theme.amber))
                    }
                }
                .frame(height: 58)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .contentShape(Rectangle())
                .chartZooming($zoom, plotX: 46, plotWidth: width - 46)
                .padding(.top, 8)
                .accessibilityElement()
                .accessibilityLabel("Movement through the night. Taller bars mean more movement.")
                .accessibilityValue("\(restless) restless \(restless == 1 ? "stretch" : "stretches")")
                ChartNote("Restless: at least 5 seconds of movement in two windows in a row. Our own threshold; actigraphy has no standard one (Smith 2018).")
                    .padding(.top, 6)
            }
        }
        .dataCard()
    }

    /// Runs of at least two back-to-back windows with 5 s of movement or more. A lone window is
    /// more often a twitch than restlessness, as actigraphy counts bouts of at least a minute.
    static func restlessStretches(_ points: [VitalPoint]) -> Int {
        let gaps = zip(points.dropFirst(), points).map { $0.date.timeIntervalSince($1.date) }.sorted()
        let window = gaps.isEmpty ? 30 : gaps[gaps.count / 2]
        var stretches = 0, run = 0
        var previous: Date?
        for point in points {
            let adjacent = previous.map { point.date.timeIntervalSince($0) <= window * 1.5 } ?? false
            if point.value >= 5 {
                run = adjacent ? run + 1 : 1
                if run == 2 { stretches += 1 }
            } else {
                run = 0
            }
            previous = point.date
        }
        return stretches
    }
}

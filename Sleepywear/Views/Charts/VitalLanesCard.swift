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
    let points: [VitalPoint]

    func text(_ value: Double) -> String {
        let number = String(format: "%.\(decimals)f", value)
        return signed && value > 0 ? "+\(number)" : number
    }
}

/// Vitals stacked on one time axis, with a crosshair that reads every row at once.
struct NightVitalsCard: View {
    let lanes: [VitalLane]
    /// Names of vitals the ring didn't record this night, so their rows are left out.
    var hidden: [String] = []
    let domain: ClosedRange<Date>
    @State private var scrubX: CGFloat?
    @State private var width: CGFloat = 0

    private static let laneHeight: CGFloat = 52
    private static let labelColumn: CGFloat = 46

    var body: some View {
        let scale = TimeScale(domain: domain, x0: Self.labelColumn, x1: max(width, Self.labelColumn + 1))
        let selected = scrubX.map { scale.date(at: $0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("VITALS THROUGH THE NIGHT").accessibilityAddTraits(.isHeader)
                Spacer()
                Eyebrow(selected.map(Format.clock) ?? "DRAG TO READ", color: selected == nil ? Theme.text2 : Theme.text1)
                    .accessibilityHidden(true)
            }
            Canvas { context, size in
                draw(in: context, size: size, scale: TimeScale(domain: domain, x0: Self.labelColumn, x1: size.width), selected: selected)
            }
            .frame(height: 36 + CGFloat(lanes.count) * Self.laneHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrubbing($scrubX)
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel("Vitals through the night on one time axis. Lines break where the ring has no data.")
            .accessibilityValue(lanes.map { lane in
                let values = lane.points.map(\.value)
                return "\(lane.name) \(lane.text(values.min() ?? 0)) to \(lane.text(values.max() ?? 0)) \(lane.unit)"
            }.joined(separator: ". "))
            ChartNote(footnote).padding(.top, 8)
        }
        .dataCard()
    }

    private var footnote: String {
        let units = lanes.map(\.unit).joined(separator: " · ")
        let missing = hidden.isEmpty ? "Band: middle 50% of the night. Hatched: no data from the ring."
            : "\(hidden.joined(separator: " and ")) \(hidden.count == 1 ? "wasn't" : "weren't") recorded, so \(hidden.count == 1 ? "its row is" : "their rows are") hidden."
        return "\(units). \(missing)"
    }

    private func draw(in context: GraphicsContext, size: CGSize, scale: TimeScale, selected: Date?) {
        let bottom = 18 + CGFloat(lanes.count) * Self.laneHeight
        for tick in scale.ticks(everyHours: 2) {
            context.verticalLine(at: scale.x(tick), from: 18, to: bottom, color: Theme.grid)
            context.draw(ChartText.axis(ChartText.hour(tick)), at: CGPoint(x: scale.x(tick), y: bottom + 10), anchor: .center)
        }
        let flip = (selected.map(scale.x) ?? 0) > size.width - 56
        for (index, lane) in lanes.enumerated() {
            let top = 18 + CGFloat(index) * Self.laneHeight
            let values = lane.points.map(\.value)
            let low = values.min() ?? 0, high = values.max() ?? 1
            let pad = max((high - low) * 0.12, 0.5)
            let y = ValueScale(low: low - pad, high: high + pad, top: top + 6, bottom: top + Self.laneHeight - 6)
            let q1 = y.y(VitalPoint.percentile(values, 0.25)), q3 = y.y(VitalPoint.percentile(values, 0.75))
            let band = CGRect(x: Self.labelColumn, y: q3, width: size.width - Self.labelColumn, height: max(q1 - q3, 2))
            context.fill(Path(roundedRect: band, cornerRadius: 2), with: .color(lane.color.opacity(0.13)))
            context.hatchGaps(VitalPoint.gaps(lane.points, in: domain), scale: scale, top: top + 2, bottom: top + Self.laneHeight - 2)
            context.strokeRuns(VitalPoint.runs(lane.points).map { $0.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) } },
                               color: lane.color)
            context.draw(ChartText.label(lane.title), at: CGPoint(x: 0, y: top + 9), anchor: .leading)
            if let selected, let nearest = lane.points.nearest(to: selected, within: 900) {
                let point = CGPoint(x: scale.x(nearest.date), y: y.y(nearest.value))
                context.ringDot(at: point, color: lane.color)
                context.drawHaloed(ChartText.axis(lane.text(nearest.value), color: Theme.text1, size: 11),
                                   at: CGPoint(x: scale.x(selected) + (flip ? -7 : 7), y: top + 9), anchor: flip ? .trailing : .leading)
            }
        }
        if let selected {
            context.verticalLine(at: scale.x(selected), from: 16, to: bottom, color: Theme.text2)
        }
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

/// Seconds of movement in each stretch of the night.
struct MovementCard: View {
    let points: [VitalPoint]
    let domain: ClosedRange<Date>

    var body: some View {
        let restless = points.filter { $0.value >= 5 }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("MOVEMENT").accessibilityAddTraits(.isHeader)
                Spacer()
                if !points.isEmpty {
                    Eyebrow("\(restless) RESTLESS \(restless == 1 ? "STRETCH" : "STRETCHES")")
                }
            }
            if points.isEmpty {
                Text("No movement recorded for this night").font(.subheadline).foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            } else {
                let high = Swift.max(points.map(\.value).max() ?? 1, 1)
                Canvas { context, size in
                    let scale = TimeScale(domain: domain, x0: 46, x1: size.width)
                    for tick in scale.ticks(everyHours: 2) {
                        context.verticalLine(at: scale.x(tick), from: 0, to: 40, color: Theme.grid)
                        context.draw(ChartText.axis(ChartText.hour(tick)), at: CGPoint(x: scale.x(tick), y: 50), anchor: .center)
                    }
                    context.draw(ChartText.label("Move"), at: CGPoint(x: 0, y: 32), anchor: .leading)
                    for point in points where point.value > 0 {
                        let height = Swift.max(1, 38 * point.value / high)
                        let rect = CGRect(x: scale.x(point.date), y: 40 - height, width: 1.7, height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 0.8), with: .color(Theme.amber))
                    }
                }
                .frame(height: 58)
                .padding(.top, 12)
                .accessibilityElement()
                .accessibilityLabel("Movement through the night. Taller bars mean more movement.")
                .accessibilityValue("\(restless) restless \(restless == 1 ? "stretch" : "stretches")")
            }
        }
        .dataCard()
    }
}

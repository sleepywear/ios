import SwiftUI

/// Maps a span of time onto a horizontal run of points.
struct TimeScale {
    let domain: ClosedRange<Date>
    let x0: CGFloat
    let x1: CGFloat

    private var span: TimeInterval { max(1, domain.upperBound.timeIntervalSince(domain.lowerBound)) }

    func x(_ date: Date) -> CGFloat {
        x0 + (x1 - x0) * CGFloat(date.timeIntervalSince(domain.lowerBound) / span)
    }

    func date(at x: CGFloat) -> Date {
        let fraction = min(max((x - x0) / max(x1 - x0, 1), 0), 1)
        return domain.lowerBound.addingTimeInterval(span * Double(fraction))
    }

    /// Clock-aligned ticks spaced so about `target` fit, from every 15 minutes up to every 6 hours.
    func ticks(target: Int = 4) -> (dates: [Date], minutes: Int) {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound) / 60
        let minutes = [15, 30, 60, 120, 180, 360].first { span / Double($0) <= Double(target) + 0.5 } ?? 360
        let calendar = Calendar.current
        guard var tick = calendar.dateInterval(of: .hour, for: domain.lowerBound)?.start else { return ([], minutes) }
        var dates: [Date] = []
        while tick < domain.upperBound {
            let minute = calendar.component(.hour, from: tick) * 60 + calendar.component(.minute, from: tick)
            if tick > domain.lowerBound, minute % minutes == 0 { dates.append(tick) }
            tick = tick.addingTimeInterval(15 * 60)
        }
        return (dates, minutes)
    }

    /// Whole hours inside the domain that fall on a multiple of `every` (midnight, 2 AM, 4 AM…).
    func ticks(everyHours every: Int) -> [Date] {
        let calendar = Calendar.current
        guard var hour = calendar.dateInterval(of: .hour, for: domain.lowerBound)?.end else { return [] }
        var ticks: [Date] = []
        while hour < domain.upperBound {
            if calendar.component(.hour, from: hour) % every == 0 { ticks.append(hour) }
            hour = hour.addingTimeInterval(3600)
        }
        return ticks
    }
}

/// A value range mapped onto a vertical run of points, top to bottom.
struct ValueScale {
    let low: Double
    let high: Double
    let top: CGFloat
    let bottom: CGFloat

    func y(_ value: Double) -> CGFloat {
        let fraction = (value - low) / max(high - low, 0.0001)
        return bottom - (bottom - top) * CGFloat(min(max(fraction, 0), 1))
    }
}

enum ChartText {
    static func axis(_ string: String, color: Color = Theme.text2, size: CGFloat = 10) -> Text {
        Text(string).font(.mono(size, relativeTo: .caption2)).foregroundStyle(color)
    }

    static func label(_ string: String, color: Color = Theme.text2, size: CGFloat = 11) -> Text {
        Text(string.uppercased()).font(.mono(size, relativeTo: .caption2)).tracking(size * 0.08).foregroundStyle(color)
    }

    static func hour(_ date: Date) -> String {
        date.formatted(.dateTime.hour())
    }

    /// An axis tick: the hour alone on hour ticks, the clock time when zoomed in past them.
    static func tick(_ date: Date, minutes: Int) -> String {
        minutes < 60 ? Format.clock(date) : hour(date)
    }
}

extension GraphicsContext {
    func verticalLine(at x: CGFloat, from top: CGFloat, to bottom: CGFloat, color: Color, width: CGFloat = 1, dash: [CGFloat] = []) {
        var path = Path()
        path.move(to: CGPoint(x: x, y: top))
        path.addLine(to: CGPoint(x: x, y: bottom))
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
    }

    func horizontalLine(at y: CGFloat, from left: CGFloat, to right: CGFloat, color: Color, width: CGFloat = 1) {
        var path = Path()
        path.move(to: CGPoint(x: left, y: y))
        path.addLine(to: CGPoint(x: right, y: y))
        stroke(path, with: .color(color), lineWidth: width)
    }

    /// Text over a small card-coloured plate, so a value stays readable on top of a line.
    func drawHaloed(_ text: Text, at point: CGPoint, anchor: UnitPoint) {
        let resolved = resolve(text)
        let size = resolved.measure(in: CGSize(width: 200, height: 40))
        let origin = CGPoint(x: point.x - size.width * anchor.x, y: point.y - size.height * anchor.y)
        fill(Path(roundedRect: CGRect(origin: origin, size: size).insetBy(dx: -2, dy: 0), cornerRadius: 3), with: .color(Theme.card))
        draw(resolved, at: point, anchor: anchor)
    }

    /// A polyline through the points, lifted wherever a run of readings ends.
    func strokeRuns(_ runs: [[CGPoint]], color: Color, width: CGFloat = 2) {
        var path = Path()
        for run in runs {
            guard let first = run.first else { continue }
            path.move(to: first)
            if run.count == 1 {
                path.addEllipse(in: CGRect(x: first.x - 1, y: first.y - 1, width: 2, height: 2))
            }
            for point in run.dropFirst() { path.addLine(to: point) }
        }
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// Diagonal hatching over a stretch the ring has no data for, as sleepypod draws a vitals stall.
    func hatch(_ rect: CGRect, color: Color = Theme.amber, edges: Bool = true) {
        guard rect.width > 0.5, rect.height > 0 else { return }
        var clipped = self
        clipped.clip(to: Path(rect))
        // Lines sit on a fixed grid (x + y a multiple of the step), so neighbouring gaps join without a seam.
        let step: CGFloat = 6 * 2.squareRoot()
        var lines = Path()
        var sum = ((rect.minX + rect.minY) / step).rounded(.down) * step
        while sum < rect.maxX + rect.maxY {
            lines.move(to: CGPoint(x: sum - rect.maxY, y: rect.maxY))
            lines.addLine(to: CGPoint(x: sum - rect.minY, y: rect.minY))
            sum += step
        }
        clipped.stroke(lines, with: .color(color.opacity(0.45)), lineWidth: 1)
        if edges {
            verticalLine(at: rect.minX, from: rect.minY, to: rect.maxY, color: color.opacity(0.7))
            verticalLine(at: rect.maxX, from: rect.minY, to: rect.maxY, color: color.opacity(0.7))
        }
    }

    /// Hatches each gap in a series between the plot's left and right edges.
    func hatchGaps(_ gaps: [ClosedRange<Date>], scale: TimeScale, top: CGFloat, bottom: CGFloat) {
        for gap in gaps {
            let left = max(scale.x(gap.lowerBound), scale.x0), right = min(scale.x(gap.upperBound), scale.x1)
            hatch(CGRect(x: left, y: top, width: right - left, height: bottom - top))
        }
    }

    /// A bar rising from its baseline: rounded at the data end, square where it meets the axis.
    func fillColumn(_ rect: CGRect, color: Color, radius: CGFloat = 4) {
        let r = min(radius, rect.width / 2, rect.height)
        fill(UnevenRoundedRectangle(topLeadingRadius: r, topTrailingRadius: r, style: .continuous).path(in: rect), with: .color(color))
    }

    func ringDot(at point: CGPoint, color: Color, radius: CGFloat = 3, width: CGFloat = 1.5) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        fill(Path(ellipseIn: rect), with: .color(Theme.card))
        stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: width)
    }
}

/// How far a time chart is zoomed in, and where: `scale` 1 shows the whole domain.
struct ChartZoom: Equatable {
    var scale: CGFloat = 1
    /// The fraction of the domain at the middle of the view.
    var center: CGFloat = 0.5

    static let maxScale: CGFloat = 12

    var isZoomed: Bool { scale > 1.01 }

    func visible(_ domain: ClosedRange<Date>) -> ClosedRange<Date> {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let start = Double(clampedCenter - 0.5 / scale) * span
        return domain.lowerBound.addingTimeInterval(start)...domain.lowerBound.addingTimeInterval(start + span / Double(scale))
    }

    var clampedCenter: CGFloat { min(max(center, 0.5 / scale), 1 - 0.5 / scale) }
}

/// Pinch to zoom a time chart around the fingers, drag sideways to pan once zoomed.
struct ChartZooming: ViewModifier {
    @Binding var zoom: ChartZoom
    /// Where the plot starts and how wide it is, in the chart's own coordinates.
    let plotX: CGFloat
    let plotWidth: CGFloat
    /// Panning pauses while a crosshair is up, so dragging reads values instead.
    var panEnabled = true
    @State private var start: ChartZoom?

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let base = start ?? zoom
                        if start == nil { start = zoom }
                        let scale = min(max(base.scale * value.magnification, 1), ChartZoom.maxScale)
                        // Keep the moment under the fingers where it is.
                        let offset = (value.startLocation.x - plotX) / max(plotWidth, 1) - 0.5
                        let anchor = base.clampedCenter + offset / base.scale
                        zoom = ChartZoom(scale: scale, center: anchor - offset / scale)
                        zoom.center = zoom.clampedCenter
                    }
                    .onEnded { _ in
                        start = nil
                        if !zoom.isZoomed { zoom = ChartZoom() }
                    }
            )
            .gesture(ChartPan(zoom: $zoom, plotWidth: plotWidth, enabled: panEnabled && zoom.isZoomed))
    }
}

/// Drag sideways to pan a zoomed chart. A UIKit recognizer rather than a DragGesture so it can decline to begin:
/// a SwiftUI drag inside the page's ScrollView claims vertical swipes too, and the page stops scrolling.
private struct ChartPan: UIGestureRecognizerRepresentable {
    @Binding var zoom: ChartZoom
    let plotWidth: CGFloat
    let enabled: Bool

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = false
        var start: ChartZoom?

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.enabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            context.coordinator.start = zoom
        case .changed:
            guard let base = context.coordinator.start, let translation = context.converter.localTranslation else { return }
            zoom.center = base.clampedCenter - translation.x / max(plotWidth, 1) / base.scale
            zoom.center = zoom.clampedCenter
        default:
            context.coordinator.start = nil
        }
    }
}

/// "Reset" beside a zoomed chart's title.
struct ZoomResetButton: View {
    @Binding var zoom: ChartZoom
    var body: some View {
        if zoom.isZoomed {
            Button {
                Haptics.tap()
                withAnimation(.smooth) { zoom = ChartZoom() }
            } label: {
                Text("RESET").font(.mono(11, relativeTo: .caption2)).tracking(0.9).foregroundStyle(Theme.text1)
                    .padding(.horizontal, 10).frame(minHeight: 28)
                    .chromeSurface(Capsule(), interactive: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset zoom")
        }
    }
}

extension View {
    func chartZooming(_ zoom: Binding<ChartZoom>, plotX: CGFloat, plotWidth: CGFloat, panEnabled: Bool = true) -> some View {
        modifier(ChartZooming(zoom: zoom, plotX: plotX, plotWidth: plotWidth, panEnabled: panEnabled))
    }
}

/// The same hatching as a view, for placeholders drawn outside a canvas.
struct Hatch: View {
    var color = Theme.amber
    var body: some View {
        Canvas { context, size in
            context.hatch(CGRect(origin: .zero, size: size), color: color, edges: false)
        }
        .accessibilityHidden(true)
    }
}

/// Touch and hold, then drag, to read a chart; a quick swipe still scrolls the page.
struct Scrubbing: ViewModifier {
    @Binding var x: CGFloat?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.12)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        if case .second(true, let drag?) = value {
                            if x == nil { Haptics.tap() }
                            x = drag.location.x
                        }
                    }
            )
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                Haptics.tap()
                x = x == nil ? tap.location.x : nil
            })
    }
}

extension View {
    func scrubbing(_ x: Binding<CGFloat?>) -> some View { modifier(Scrubbing(x: x)) }
}

/// The ring around a night's score.
struct ScoreRing: View {
    let score: Double
    var size: CGFloat = 112

    var body: some View {
        let line = size / 12
        ZStack {
            Circle().stroke(Theme.track, lineWidth: line)
            Circle().trim(from: 0, to: min(max(score / 100, 0), 1))
                .stroke(Theme.text1, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(Format.number(score)).font(.mono(size * 0.33, weight: .light, relativeTo: .largeTitle)).foregroundStyle(Theme.text1)
                Text("of 100").font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
            }
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Sleep score")
        .accessibilityValue("\(Int(score.rounded())) out of 100")
    }
}

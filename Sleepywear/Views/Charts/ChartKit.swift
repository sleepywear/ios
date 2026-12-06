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
    func strokeRuns(_ runs: [[CGPoint]], color: Color, width: CGFloat = 1.5) {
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

    func ringDot(at point: CGPoint, color: Color, radius: CGFloat = 3, width: CGFloat = 1.5) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        fill(Path(ellipseIn: rect), with: .color(Theme.card))
        stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: width)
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
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            Circle().stroke(Theme.border1, lineWidth: 5)
            Circle().trim(from: 0, to: min(max(score / 100, 0), 1))
                .stroke(Theme.text1, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(Format.number(score)).font(.mono(24, weight: .light, relativeTo: .title2)).foregroundStyle(Theme.text1)
        }
        .padding(2.5)
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Sleep score")
        .accessibilityValue("\(Int(score.rounded())) out of 100")
    }
}

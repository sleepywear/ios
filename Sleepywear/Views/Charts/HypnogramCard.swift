import SwiftUI

extension SleepStage {
    var color: Color {
        switch self {
        case .wake: Theme.stageWake
        case .rem: Theme.stageREM
        case .light: Theme.stageLight
        case .deep: Theme.stageDeep
        }
    }
}

enum StageDrawing {
    /// Bars in four lanes (awake at the top, deep at the bottom), joined by thin risers where the stage changes.
    static func draw(_ segments: [StageSegment], in context: GraphicsContext, scale: TimeScale,
                     top: CGFloat, laneGap: CGFloat, barHeight: CGFloat, radius: CGFloat) {
        let segments = binned(segments, scale: scale, width: 2)
        func center(_ stage: SleepStage) -> CGFloat {
            top + barHeight / 2 + CGFloat(SleepStage.display.firstIndex(of: stage) ?? 0) * laneGap
        }
        for (previous, segment) in zip(segments, segments.dropFirst()) where previous.stage != segment.stage {
            let x = scale.x(segment.start)
            let a = center(previous.stage), b = center(segment.stage)
            context.verticalLine(at: x, from: min(a, b), to: max(a, b), color: Theme.text3)
        }
        for segment in segments {
            let x = scale.x(segment.start)
            let rect = CGRect(x: x, y: center(segment.stage) - barHeight / 2,
                              width: max(1.5, scale.x(segment.end) - x), height: barHeight)
            context.fill(Path(roundedRect: rect, cornerRadius: min(radius, rect.width / 2)), with: .color(segment.stage.color))
        }
    }
}

extension StageDrawing {
    /// Stages at the chart's resolution: each `width`-point column takes the stage it holds longest. A long
    /// night of 30-second steps would otherwise squeeze into slivers narrower than a pixel and read as a comb.
    /// Only the drawing is binned; totals come from the segments themselves.
    static func binned(_ segments: [StageSegment], scale: TimeScale, width: CGFloat) -> [StageSegment] {
        var columns: [StageSegment] = []
        var next = 0
        var x = scale.x0
        while x < scale.x1 {
            let start = scale.date(at: x), end = scale.date(at: min(x + width, scale.x1))
            x += width
            while next < segments.count, segments[next].end <= start { next += 1 }
            var held: [SleepStage: TimeInterval] = [:]
            var index = next
            while index < segments.count, segments[index].start < end {
                let overlap = min(end, segments[index].end).timeIntervalSince(max(start, segments[index].start))
                if overlap > 0 { held[segments[index].stage, default: 0] += overlap }
                index += 1
            }
            guard let stage = held.max(by: { $0.value < $1.value })?.key else { continue }
            if let last = columns.last, last.stage == stage, last.end == start {
                columns[columns.count - 1] = StageSegment(stage: stage, start: last.start, end: end)
            } else {
                columns.append(StageSegment(stage: stage, start: start, end: end))
            }
        }
        return columns
    }
}

/// Sleep stages in four labelled lanes over the night, with the time spent in each beneath.
struct HypnogramCard: View {
    let segments: [StageSegment]
    let domain: ClosedRange<Date>
    var title = "STAGES"
    /// Shown on the right of the title, e.g. "ESTIMATE".
    var badge: String?
    /// For estimated stages, which leave epochs without heartbeats unstaged: spread each stage's share over the
    /// whole stay in bed, as time asleep is, so the totals add up to it.
    var scaledTo: TimeInterval?
    /// A longer explanation behind an ⓘ beside the title, keeping the card short.
    var info: String?
    @State private var showingInfo = false
    var note = "The ring's estimate, in 30-second steps. It matches a sleep lab on about 4 of every 5 steps and on asleep vs awake about 9 of 10; brief wakes are the least reliable (Svensson 2024; Robbins 2024)."
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var zoom = ChartZoom()
    @State private var width: CGFloat = 0

    private static let laneGap: CGFloat = 32
    private static let barHeight: CGFloat = 24
    private static var plotBottom: CGFloat { barHeight + 3 * laneGap + 4 }

    private var totals: [(stage: SleepStage, seconds: Int)] {
        let staged = segments.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        let factor = scaledTo.map { staged > 0 ? $0 / staged : 1 } ?? 1
        return SleepStage.display.map { stage in
            (stage, Int((segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } * factor).rounded()))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(title).accessibilityAddTraits(.isHeader)
                Spacer()
                if zoom.isZoomed {
                    ZoomResetButton(zoom: $zoom)
                } else if let badge {
                    Eyebrow(badge, color: Theme.text1)
                }
                if let info {
                    Button { showingInfo = true } label: {
                        Image(systemName: "info.circle").font(.system(size: 16)).foregroundStyle(Theme.text2)
                            .frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("How these stages are estimated")
                    .sheet(isPresented: $showingInfo) { InfoSheet(title: "How it's estimated", text: info) }
                }
            }
            .frame(minHeight: 28)
            Canvas { context, size in
                let scale = TimeScale(domain: zoom.visible(domain), x0: 46, x1: size.width)
                let bottom = Self.plotBottom
                let ticks = scale.ticks(target: zoom.isZoomed ? 3 : 4)
                for tick in ticks.dates {
                    context.verticalLine(at: scale.x(tick), from: 0, to: bottom, color: Theme.grid)
                    context.draw(ChartText.axis(ChartText.tick(tick, minutes: ticks.minutes)), at: CGPoint(x: scale.x(tick), y: bottom + 10), anchor: .center)
                }
                for (lane, stage) in SleepStage.display.enumerated() {
                    let y = Self.barHeight / 2 + CGFloat(lane) * Self.laneGap
                    context.horizontalLine(at: y, from: 46, to: size.width, color: Theme.grid)
                    context.draw(ChartText.label(stage.label), at: CGPoint(x: 0, y: y), anchor: .leading)
                }
                var plot = context
                plot.clip(to: Path(CGRect(x: 46, y: 0, width: size.width - 46, height: bottom)))
                StageDrawing.draw(segments, in: plot, scale: scale, top: 0, laneGap: Self.laneGap, barHeight: Self.barHeight, radius: 4)
            }
            .frame(height: Self.plotBottom + 20)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(Rectangle())
            .chartZooming($zoom, plotX: 46, plotWidth: width - 46)
            .onChange(of: domain) { zoom = ChartZoom() }
            .accessibilityZoomAction { action in
                withAnimation(.smooth) {
                    zoom.scale = min(max(zoom.scale * (action.direction == .zoomIn ? 2 : 0.5), 1), ChartZoom.maxScale)
                    zoom.center = zoom.clampedCenter
                }
            }
            .padding(.top, 12)
            .accessibilityElement()
            .accessibilityLabel("Sleep stages from \(Format.clock(domain.lowerBound)) to \(Format.clock(domain.upperBound)) in four lanes, top to bottom: awake, REM, light, deep")
            .accessibilityValue(totals.map { "\($0.stage.label) \(Format.duration($0.seconds))" }.joined(separator: ", "))
            // Colour is never the only key: every stage is named beside its swatch.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ForEach(totals, id: \.stage) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Swatch(color: entry.stage.color)
                            Eyebrow(entry.stage.label.uppercased())
                        }
                        Text(Format.duration(entry.seconds)).font(.mono(15, relativeTo: .subheadline)).foregroundStyle(Theme.text1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 14)
            .accessibilityHidden(true)
            ChartNote(note)
                .padding(.top, 12)
        }
        .dataCard()
    }
}

/// Stands in for the stages chart on a night the ring didn't stage.
struct StagesMissingCard: View {
    let night: Summary.Night

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Eyebrow("STAGES")
                Spacer()
                Eyebrow("NOT RECORDED", color: Theme.text1)
            }
            Hatch().frame(height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.amber.opacity(0.7), lineWidth: 1))
            Text("No sleep stages for this night. In bed from \(Format.clock(night.start)) to \(Format.clock(night.end)).")
                .font(.subheadline).foregroundStyle(Theme.text1)
                .fixedSize(horizontal: false, vertical: true)
            Text("Some rings leave staging to the phone, and any ring can stop staging when its battery runs low. The rest of this night's data is unaffected.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .dataCard()
        .accessibilityElement(children: .combine)
    }
}

/// The night's headline: time asleep (or in bed) and the hours kept.
struct NightSummaryCard: View {
    let night: Summary.Night
    let hasStages: Bool
    /// Time asleep by the estimated stages, for a night the ring didn't stage.
    var estimatedAsleep: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                if hasStages, let asleep = night.asleepSeconds {
                    Eyebrow("TIME ASLEEP")
                    Figure(Format.duration(asleep)).padding(.top, 6)
                    FigureNote("in bed \(Format.duration(night.inBedSeconds))").padding(.top, 6)
                } else {
                    Eyebrow("TIME IN BED")
                    Figure(Format.duration(night.inBedSeconds)).padding(.top, 6)
                }
                FigureNote("\(Format.clock(night.start)) → \(Format.clock(night.end))")
                    .padding(.top, hasStages && night.asleepSeconds != nil ? 0 : 6)
                    .accessibilityLabel("From \(Format.clock(night.start)) to \(Format.clock(night.end))")
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !hasStages {
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                    Eyebrow("TIME ASLEEP")
                    Text(estimatedAsleep.map(Format.duration) ?? "—").font(.mono(17, relativeTo: .body)).foregroundStyle(Theme.text1)
                    Text(estimatedAsleep == nil ? "needs stages" : "estimated").font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(estimatedAsleep.map { "Time asleep, estimated, \(Format.duration($0))" } ?? "Time asleep needs stages")
            }
        }
        .dataCard()
    }
}

/// A short explanation in a half-height sheet, for detail that would crowd its card.
struct InfoSheet: View {
    let title: String
    let text: String
    var sources: [Source] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(text).font(.subheadline).foregroundStyle(Theme.text1)
                        .fixedSize(horizontal: false, vertical: true)
                    if !sources.isEmpty { SourceList(sources: sources) }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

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

/// Sleep stages in four labelled lanes over the night, with the time spent in each beneath.
struct HypnogramCard: View {
    let segments: [StageSegment]
    let domain: ClosedRange<Date>
    var title = "STAGES"
    /// Shown on the right of the title, e.g. "ESTIMATE".
    var badge: String?
    var note = "The ring's estimate, in 30-second steps. It matches a sleep lab on about 4 of every 5 steps and on asleep vs awake about 9 of 10; brief wakes are the least reliable (Svensson 2024; Robbins 2024)."
    @Environment(\.dynamicTypeSize) private var typeSize

    private var totals: [(stage: SleepStage, seconds: Int)] {
        SleepStage.display.map { stage in
            (stage, Int(segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(title).accessibilityAddTraits(.isHeader)
                Spacer()
                if let badge { Eyebrow(badge, color: Theme.text1) }
            }
            Canvas { context, size in
                let scale = TimeScale(domain: domain, x0: 46, x1: size.width)
                for tick in scale.ticks(everyHours: 2) {
                    context.verticalLine(at: scale.x(tick), from: 0, to: 98, color: Theme.grid)
                    context.draw(ChartText.axis(ChartText.hour(tick)), at: CGPoint(x: scale.x(tick), y: 106), anchor: .center)
                }
                for (lane, stage) in SleepStage.display.enumerated() {
                    let y = 10 + CGFloat(lane) * 26
                    context.horizontalLine(at: y, from: 46, to: size.width, color: Theme.grid)
                    context.draw(ChartText.label(stage.label), at: CGPoint(x: 0, y: y), anchor: .leading)
                }
                StageDrawing.draw(segments, in: context, scale: scale, top: 0, laneGap: 26, barHeight: 20, radius: 3)
            }
            .frame(height: 116)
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

/// The night's headline: time asleep (or in bed), the hours kept, and the ring's score beside them.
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
            if hasStages, let score = night.sleepScore?.score {
                VStack(spacing: 6) {
                    ScoreRing(score: score)
                    Eyebrow("SCORE").accessibilityHidden(true)
                }
            } else if !hasStages {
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

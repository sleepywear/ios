import SwiftUI

extension SleepStage {
    var color: Color {
        switch self {
        case .wake: Theme.warm
        case .rem: Theme.violet
        case .light: Theme.cool
        case .deep: Theme.indigo
        }
    }
}

/// Sleep stages as four lanes over the night, with the time spent in each beneath.
struct HypnogramCard: View {
    let segments: [StageSegment]
    let domain: ClosedRange<Date>
    @Environment(\.dynamicTypeSize) private var typeSize

    private var totals: [(stage: SleepStage, seconds: Int)] {
        SleepStage.display.map { stage in
            (stage, Int(segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("STAGES")
                Spacer()
                Eyebrow("FROM THE RING", size: 10, color: Theme.text3)
            }
            Canvas { context, size in
                let total = max(1, domain.upperBound.timeIntervalSince(domain.lowerBound))
                for segment in segments {
                    guard let lane = SleepStage.display.firstIndex(of: segment.stage) else { continue }
                    let x = size.width * segment.start.timeIntervalSince(domain.lowerBound) / total
                    let width = max(2, size.width * segment.end.timeIntervalSince(segment.start) / total)
                    let rect = CGRect(x: x, y: CGFloat(lane) * 23 + 2, width: width, height: 14)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(segment.stage.color))
                }
            }
            .frame(height: 88)
            .accessibilityElement()
            .accessibilityLabel("Sleep stages through the night")
            .accessibilityValue(totals.map { "\($0.stage.label) \(Format.duration($0.seconds))" }.joined(separator: ", "))
            HStack {
                Text(Format.clock(domain.lowerBound))
                Spacer()
                Text(Format.clock(domain.upperBound))
            }
            .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
            .accessibilityHidden(true)
            // Colour is never the only key: every stage is named beside its swatch.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ForEach(totals, id: \.stage) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(entry.stage.color).frame(width: 7, height: 7)
                            Text(entry.stage.label).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                        }
                        Text(Format.duration(entry.seconds)).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityHidden(true)
        }
        .cardStyle()
    }
}

/// The night's headline: an optional score ring beside time asleep (or in bed) and the hours kept.
struct NightSummaryCard: View {
    let night: Summary.Night
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
        layout {
            if let score = night.sleepScore?.score {
                ZStack {
                    Circle().stroke(Theme.track, lineWidth: 6)
                    Circle().trim(from: 0, to: min(max(score / 100, 0), 1))
                        .stroke(score >= 70 ? Theme.green : Theme.amber, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(Format.number(score)).font(.mono(24, relativeTo: .title2)).foregroundStyle(Theme.text1)
                }
                .frame(width: 78, height: 78)
                .accessibilityElement()
                .accessibilityLabel("Sleep score")
                .accessibilityValue("\(Int(score.rounded())) out of 100")
            }
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(night.asleepSeconds == nil ? "IN BED" : "ASLEEP")
                Text(Format.duration(night.asleepSeconds ?? night.inBedSeconds))
                    .font(.mono(28, weight: .light, relativeTo: .title)).foregroundStyle(Theme.text1)
                Text("\(Format.clock(night.start)) → \(Format.clock(night.end))")
                    .font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                    .accessibilityLabel("From \(Format.clock(night.start)) to \(Format.clock(night.end))")
            }
            Spacer(minLength: 0)
        }
        .cardStyle(vertical: 18)
    }
}

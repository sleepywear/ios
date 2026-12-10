import SwiftUI

/// Stages for a night the ring didn't stage, by the built-in rules or the chosen model, switchable here.
/// Its share asleep gives the night's time asleep; the score leaves the stages themselves out.
struct EstimatedStagesCard: View {
    let night: Summary.Night
    let inputs: NightStagingInputs
    @Environment(StageModelLibrary.self) private var library

    var body: some View {
        @Bindable var library = library
        let domain = night.start...night.end
        let estimate = estimate(library.selectedID)
        VStack(alignment: .leading, spacing: 10) {
            if !library.models.isEmpty {
                HStack(spacing: 8) {
                    Eyebrow("STAGED BY")
                    Spacer(minLength: 8)
                    Menu {
                        Picker("Staged by", selection: $library.selectedID) {
                            Label("Rules", systemImage: "function").tag(StageModelLibrary.rulesID)
                            ForEach(library.models) { model in
                                Label("\(model.name) \(model.version)", systemImage: model.symbol).tag(model.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: library.selected?.symbol ?? "function").font(.system(size: 13))
                            Text(library.selected?.name ?? "Rules").font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Theme.text1)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .chromeSurface(Capsule(), interactive: false)
                    }
                    .sensoryFeedback(.selection, trigger: library.selectedID)
                    .accessibilityLabel("Staged by \(library.selected?.name ?? "Rules"), choose a stager")
                }
            }
            if estimate.segments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("ESTIMATED STAGES")
                    Text(estimate.empty).font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .dataCard()
            } else {
                HypnogramCard(segments: estimate.segments, domain: domain, title: "ESTIMATED STAGES", badge: estimate.badge,
                              scaledTo: Double(night.inBedSeconds), info: estimate.note,
                              note: "An estimate, not the ring's staging. Gaps had no heartbeats; totals are spread over your time in bed.")
            }
        }
    }

    private func estimate(_ id: String) -> (segments: [StageSegment], badge: String, note: String, empty: String) {
        if id != StageModelLibrary.rulesID, let model = library.selected {
            return (Staging.estimate(inputs, night: night, model: model),
                    "MODEL · ESTIMATE",
                    "\(model.name) \(model.version), in 5-minute steps from the ring's heart rate and movement, smoothed across the night\(model.trainedOn.map { ". Trained on \($0)" } ?? ""). Experimental; gaps had no heartbeats.",
                    "Too few heartbeats this night for \(model.name) to stage it.")
        }
        return (Staging.estimate(inputs, night: night, model: nil),
                "RULES · ESTIMATE",
                "Rules over the ring's heart rate, HRV and movement, in 30-second steps (open_health's signal staging). A rough guide, not the ring's staging.",
                "The night is too short, or has too little heart rate, for the rules to stage it.")
    }
}

/// On a night the ring staged: how closely the rules and each model agree with it, epoch for epoch.
/// This is how a model earns trust on your own nights before you lean on its estimates.
struct StagingCheckCard: View {
    let night: Summary.Night
    let inputs: NightStagingInputs
    @Environment(StageModelLibrary.self) private var library

    var body: some View {
        let ring = night.stagesFull ?? []
        let rows: [(String, Staging.Agreement)] =
            (inputs.rules.map { [("Rules", Staging.agreement(rules: $0, ring: ring))] } ?? [])
            + library.models.map { model in
                (model.name, Staging.agreement(model: model.stages(inputs, night: night), ring: ring))
            }
        if rows.contains(where: { $0.1.epochs > 0 }) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("ESTIMATES VS THE RING").accessibilityAddTraits(.isHeader)
                RowStack {
                    ForEach(rows, id: \.0) { name, agreement in
                        ValueRow(title: name, height: 44) {
                            Text(agreement.accuracy.map { a in
                                "\(Int((a * 100).rounded()))% · κ \(agreement.kappa.map { String(format: "%.2f", $0) } ?? "—")"
                            } ?? "—")
                            .font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
                        }
                    }
                }
                .padding(.top, 4)
                ChartNote("Share of epochs where each estimate picks the ring's stage, and Cohen's κ, which discounts agreement by chance: 0 is chance, 1 is perfect. For scale, the ring against a sleep lab is about 0.65 (Robbins 2024).")
                    .padding(.top, 8)
            }
            .dataCard()
        }
    }
}

import SwiftUI

/// Stages for a night the ring didn't stage, by the built-in rules or the chosen model, switchable here.
/// Kept out of the night's totals and score: those stay the ring's own.
struct EstimatedStagesCard: View {
    let night: Summary.Night
    let inputs: NightStagingInputs
    @Environment(StageModelLibrary.self) private var library
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var library = library
        let domain = night.start...night.end
        let estimate = estimate(library.selectedID)
        VStack(alignment: .leading, spacing: 10) {
            if !library.models.isEmpty {
                HStack(spacing: 2) {
                    option(StageModelLibrary.rulesID, title: "Rules", selection: $library.selectedID)
                    ForEach(library.models) { model in option(model.id, title: model.name, selection: $library.selectedID) }
                }
                .padding(3)
                .chromeSurface(Capsule(), interactive: false)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Staged by")
            }
            if estimate.segments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("ESTIMATED STAGES")
                    Text(estimate.empty).font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .dataCard()
            } else {
                HypnogramCard(segments: estimate.segments, domain: domain, title: "ESTIMATED STAGES", badge: estimate.badge, note: estimate.note)
            }
        }
    }

    private func option(_ id: String, title: String, selection: Binding<String>) -> some View {
        let selected = selection.wrappedValue == id
        return Button {
            Haptics.tap()
            selection.wrappedValue = id
        } label: {
            Text(title)
                .font(.footnote.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.text1 : Theme.text2)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? GlassFill.selected(scheme) : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func estimate(_ id: String) -> (segments: [StageSegment], badge: String, note: String, empty: String) {
        if id != StageModelLibrary.rulesID, let model = library.selected {
            let stages = model.stages(inputs, night: night)
            return (Staging.segments(stages, from: night.start, length: StageFeatures.epochSeconds),
                    "MODEL · ESTIMATE",
                    "\(model.name) \(model.version), in 5-minute steps from the ring's heart rate and movement\(model.trainedOn.map { ". Trained on \($0)" } ?? ""). Experimental; gaps had no heartbeats. Not counted in the night's totals.",
                    "Too few heartbeats this night for \(model.name) to stage it.")
        }
        return (inputs.rules.map { Staging.ruleSegments($0, from: night.start) } ?? [],
                "RULES · ESTIMATE",
                "Rules over the ring's heart rate, HRV and movement, in 30-second steps (open_health's signal staging). A rough guide, not the ring's staging; not counted in the night's totals.",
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

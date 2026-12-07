import SwiftUI

/// Settings › Sleep stage models: the rules, the bundled challenger and any imported models, each scored
/// against the ring's own stages across every night both have. The chosen one stages nights the ring didn't.
struct StageModelsSection: View {
    @Environment(RingStore.self) private var store
    @Environment(StageModelLibrary.self) private var library
    @State private var importing = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowStack {
                row(id: StageModelLibrary.rulesID, name: "Rules", symbol: "function", detail: "Built in · open_health's signal staging",
                    agreement: total { inputs, night in inputs.rules.map { Staging.agreement(rules: $0, ring: night.stagesFull ?? []) } })
                ForEach(library.models) { model in
                    row(id: model.id, name: model.name, symbol: model.symbol,
                        detail: "\(model.isBundled ? "Bundled" : "Imported") · \(model.kind) \(model.version)\(model.trainedOn.map { " · \($0)" } ?? "")",
                        agreement: total { inputs, night in
                            Staging.agreement(model: model.stages(inputs, night: night), ring: night.stagesFull ?? [])
                        })
                    .contextMenu {
                        if !model.isBundled {
                            Button("Remove", systemImage: "trash", role: .destructive) { library.remove(model) }
                        }
                    }
                }
            }
            Button("Import a model…", systemImage: "square.and.arrow.down") { importing = true }
                .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
                .padding(.top, 12)
            Text("Used only for nights the ring didn't stage. Import a portable model (.json) trained with sleepypod, or a Core ML model (.mlmodel) with its .card.json. A model must use sleepypod's challenger inputs (heart rate, its spread, movement, time of night) or its pod-native ones (adding HRV, breathing and 15-minute windows), and reproduce its own test vectors. Scores compare with the ring's stages on nights it did stage; κ 0 is chance, 1 is perfect. Touch and hold an imported model to remove it.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
            ForEach(library.problems, id: \.self) { problem in
                Text(problem).font(.footnote).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 16)
        .cardSurface()
        .fileImporter(isPresented: $importing, allowedContentTypes: StageModelLibrary.modelTypes, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task {
                    do { try await library.importModels(urls) } catch { problem = error.localizedDescription }
                }
            case .failure(let error):
                problem = error.localizedDescription
            }
        }
        .alert("Couldn't import the model", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    /// Agreement summed over every night the ring staged and the core could find inputs for.
    private func total(_ score: (NightStagingInputs, Summary.Night) -> Staging.Agreement?) -> Staging.Agreement {
        guard let data = store.data else { return Staging.Agreement() }
        return data.summary.nights.reduce(Staging.Agreement()) { sum, night in
            guard !(night.stagesFull ?? []).isEmpty, let inputs = data.staging[night.startUnix], let score = score(inputs, night) else { return sum }
            return sum + score
        }
    }

    private func row(id: String, name: String, symbol: String, detail: String, agreement: Staging.Agreement) -> some View {
        let selected = library.selectedID == id
        return Button {
            Haptics.tap()
            library.selectedID = id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18)).foregroundStyle(selected ? Theme.text1 : Theme.text3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Label(name, systemImage: symbol).font(.body).foregroundStyle(Theme.text1)
                    Text(detail).font(.footnote).foregroundStyle(Theme.text2).lineLimit(2)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(agreement.kappa.map { String(format: "κ %.2f", $0) } ?? "—")
                        .font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
                    Text(agreement.epochs > 0 ? "\(agreement.accuracy.map { Int(($0 * 100).rounded()) } ?? 0)% of \(agreement.epochs.formatted())" : "no nights yet")
                        .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                }
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

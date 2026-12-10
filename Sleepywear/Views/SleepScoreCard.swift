import SwiftUI

/// The night's score and the four rows it adds up, each with the measurement behind it.
struct SleepScoreCard: View {
    let score: SleepScore
    @State private var showingMethod = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
            layout {
                ScoreRing(score: Double(score.total))
                VStack(alignment: .leading, spacing: 10) {
                    if score.provisional { EstimateBadge(text: "PROVISIONAL") }
                    Text(score.headline).font(.title3.weight(.semibold)).foregroundStyle(Theme.text1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Rectangle().fill(Theme.border1).frame(height: 1)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(score.parts) { row($0) }
            }
            Button {
                showingMethod = true
            } label: {
                HStack {
                    Text("How it's scored").font(.subheadline).foregroundStyle(Theme.text1)
                    Spacer()
                    Image(systemName: "info.circle").font(.system(size: 16)).foregroundStyle(Theme.text2)
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Theme.active, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .dataCard()
        .sheet(isPresented: $showingMethod) { method }
    }

    private func row(_ part: SleepScore.Part) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 8) {
                    Swatch(color: part.color)
                    Text(part.title).font(.body).foregroundStyle(Theme.text1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    Text(part.points.map(String.init) ?? "—").foregroundStyle(Theme.text1)
                    Text(" / \(part.max)").foregroundStyle(Theme.text2)
                }
                .font(.mono(14, relativeTo: .subheadline))
            }
            MeterBar(value: Double(part.points ?? 0) / Double(part.max), color: part.color)
            FigureNote(part.note)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part.title)
        .accessibilityValue("\(part.points.map { "\($0) of \(part.max)" } ?? "Not scored"). \(part.note)")
    }

    private var method: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(SleepScore.method).font(.subheadline).foregroundStyle(Theme.text1)
                        .fixedSize(horizontal: false, vertical: true)
                    if score.provisional {
                        FigureNote("Your usual rests on \(score.nightsLearned) of \(Crowns.settledNights) nights so far.")
                    }
                    SourceList(sources: SleepScore.sources)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("How it's scored")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingMethod = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A thin rounded bar filled to `value`, 0 to 1.
struct MeterBar: View {
    let value: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        Capsule().fill(Theme.track).frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .accessibilityHidden(true)
    }
}

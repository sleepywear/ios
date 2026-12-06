import Charts
import SwiftUI

struct SleepScreen: View {
    @Environment(RingStore.self) private var store
    /// `startUnix` of the night on screen; nil follows the newest night.
    @State private var selectedNight: Double?

    private var nights: [Summary.Night] { store.data?.summary.mainNights ?? [] }
    private var index: Int { nights.firstIndex { $0.id == selectedNight } ?? 0 }

    var body: some View {
        DataScreen(title: "Sleep") {
            if nights.isEmpty {
                EmptyDataView(title: "No nights yet", systemImage: "moon",
                              message: "Wear your ring to bed, then sync in the morning. Your night appears here.")
            } else {
                let night = nights[index]
                pager(night)
                NightSummaryCard(night: night)
                if !night.stageSegments.isEmpty {
                    HypnogramCard(segments: night.stageSegments, domain: night.start...night.end)
                }
                tiles(night)
                let lanes = lanes(night)
                if !lanes.isEmpty {
                    VitalLanesCard(title: "THROUGH THE NIGHT", lanes: lanes, domain: night.start...night.end)
                }
                MovementCard(points: night.points(\.motion), domain: night.start...night.end)
                if night.stageSegments.isEmpty {
                    Text("Your ring didn't report sleep stages for this night, so this shows time in bed and the vitals it measured.")
                        .font(.footnote).foregroundStyle(Theme.text3)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    /// The night on screen, with a step to the nights either side of it.
    private func pager(_ night: Summary.Night) -> some View {
        HStack {
            GlassCircleButton(title: "Previous night", systemImage: "chevron.left") { move(1) }
                .disabled(index >= nights.count - 1)
                .opacity(index >= nights.count - 1 ? 0.35 : 1)
            Spacer()
            Text(night.end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
            Spacer()
            GlassCircleButton(title: "Next night", systemImage: "chevron.right") { move(-1) }
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)
        }
        .padding(.bottom, 4)
    }

    private func move(_ step: Int) {
        let target = index + step
        guard nights.indices.contains(target) else { return }
        Haptics.tap()
        selectedNight = nights[target].id
    }

    private func tiles(_ night: Summary.Night) -> some View {
        let temperature = Format.temperature(celsius: night.skinTemp)
        return VitalTileGrid {
            VitalTile(title: "RESTING HR", value: Format.number(night.rhr), unit: "bpm", spokenTitle: "Resting heart rate")
            VitalTile(title: "HRV", value: Format.number(night.hrvMs), unit: "ms", spokenTitle: "Heart rate variability")
            VitalTile(title: "BREATHING", value: Format.number(night.breathRate, decimals: 1), unit: "br/min", spokenTitle: "Breathing rate")
            VitalTile(title: "BLOOD OXYGEN", value: Format.number(night.spo2Mean), unit: "%")
            VitalTile(title: "SKIN TEMP", value: temperature.value, unit: temperature.unit, spokenTitle: "Skin temperature")
            if let efficiency = night.efficiency {
                VitalTile(title: "EFFICIENCY", value: Format.number(efficiency), unit: "%")
            }
        }
    }

    /// Heart rate, HRV, then the rest: the order sleepypod uses everywhere.
    private func lanes(_ night: Summary.Night) -> [VitalLane] {
        let fahrenheit = Locale.current.measurementSystem == .us
        return [
            VitalLane(id: "hr", title: "HEART RATE", name: "Heart rate", unit: "bpm", color: Theme.red, points: night.points(\.hr)),
            VitalLane(id: "hrv", title: "HRV", name: "Heart rate variability", unit: "ms", color: Theme.cool, points: night.points(\.hrv)),
            VitalLane(id: "spo2", title: "BLOOD OXYGEN", name: "Blood oxygen", unit: "%", color: Theme.violet, points: night.points(\.spo2)),
            VitalLane(id: "temp", title: "SKIN TEMP", name: "Skin temperature", unit: fahrenheit ? "°F" : "°C", color: Theme.warm,
                      decimals: 1, transform: { fahrenheit ? $0 * 9 / 5 + 32 : $0 }, points: night.points(\.temp)),
        ]
        .filter { $0.points.count > 1 }
    }
}

/// Seconds of movement in each stretch of the night.
struct MovementCard: View {
    let points: [VitalPoint]
    let domain: ClosedRange<Date>

    var body: some View {
        let restless = points.filter { $0.value >= 5 }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("MOVEMENT")
                Spacer()
                if !points.isEmpty {
                    Text("\(restless) restless \(restless == 1 ? "stretch" : "stretches")")
                        .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                }
            }
            if points.isEmpty {
                Text("No movement recorded for this night").font(.subheadline).foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(points) { point in
                    BarMark(x: .value("Time", point.date), y: .value("Movement", point.value), width: .fixed(1.5))
                        .foregroundStyle(Theme.amber)
                }
                .chartXScale(domain: domain)
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 2)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                        AxisValueLabel(format: .dateTime.hour())
                            .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                .frame(height: 100)
                .accessibilityLabel("Movement through the night")
                .accessibilityValue("\(restless) restless \(restless == 1 ? "stretch" : "stretches")")
            }
        }
        .cardStyle()
    }
}

/// The scaffold every data tab shares: large title, pull to sync, settings, and the load states.
struct DataScreen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(RingStore.self) private var store
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let problem = store.dataProblem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.amber)
                    }
                    if store.data == nil, store.isLoadingData {
                        LoadingBlock(height: 120)
                        LoadingBlock(height: 88)
                        LoadingBlock(height: 220)
                    } else {
                        content
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            #if DEBUG
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "scrollBottom") ? .bottom : .top)
            #endif
            .background(Theme.background)
            .navigationTitle(title)
            .refreshable { await store.sync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsSheet() }
        }
    }
}

struct EmptyDataView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
            .frame(maxWidth: .infinity, minHeight: 360)
    }
}

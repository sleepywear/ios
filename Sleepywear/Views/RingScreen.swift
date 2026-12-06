import Charts
import SleepywearCore
import SwiftUI

struct RingScreen: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        DataScreen(title: "Ring") {
            statusCard
            Button {
                Task { await store.sync() }
            } label: {
                BusyLabel(title: "Sync now", busyTitle: "Syncing…", isBusy: store.isBusy)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(store.isBusy)
            .padding(.vertical, 4)
            if let device = store.data?.summary.device {
                if let battery = device.batteryPct { batteryCard(battery, history: device.batteryHistory ?? []) }
            }
            MeasurementsSection()
                .padding(.top, 12)
            if let snapshot = store.snapshot, !snapshot.counts.isEmpty {
                GroupedSection("ON THIS IPHONE") {
                    GroupedCard {
                        SettingsRow("All events") { RowValue(snapshot.totalEvents.formatted(), mono: true, color: Theme.text1) }
                        ForEach(snapshot.counts.prefix(6)) { entry in
                            SettingsRow(entry.kind.replacingOccurrences(of: "_", with: " ")) {
                                RowValue(entry.count.formatted(), mono: true)
                            }
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                RingMark(size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        StatusDot(color: statusColor)
                        Eyebrow(statusEyebrow)
                    }
                    Text(store.serial ?? "Your ring")
                        .font(.mono(15, weight: .medium, relativeTo: .body)).foregroundStyle(Theme.text1)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Text(statusLine)
                .font(.callout).foregroundStyle(statusLineColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private func batteryCard(_ percent: Double, history: [[Double]]) -> some View {
        let points = history.compactMap { $0.count == 2 ? VitalPoint(date: Date(timeIntervalSince1970: $0[0]), value: $0[1]) : nil }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("BATTERY")
                Spacer()
                HStack(alignment: .center, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(Format.number(percent)).font(.mono(24, weight: .light, relativeTo: .title2)).foregroundStyle(Theme.text1)
                        Text("%").font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text3)
                    }
                    BatteryGlyph(percent: percent)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery")
                .accessibilityValue("\(Int(percent)) percent")
            }
            if points.count > 1 {
                Chart(points) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Battery", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(percent < 20 ? Theme.amber : Theme.green)
                        .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [0, 50, 100]) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Theme.border1)
                        AxisValueLabel().font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            .font(.mono(10, relativeTo: .caption2)).foregroundStyle(Theme.text3)
                    }
                }
                .frame(height: 90)
                .accessibilityLabel("Battery level over time")
                .accessibilityValue("Now \(Int(percent)) percent")
            }
        }
        .cardStyle()
    }

    private var statusColor: Color {
        switch store.activity {
        case .idle: Theme.green
        case .working: Theme.amber
        case .failed: Theme.red
        }
    }

    private var statusEyebrow: String {
        switch store.activity {
        case .idle: "PAIRED"
        case .working: "WORKING"
        case .failed: "NEEDS ATTENTION"
        }
    }

    private var statusLine: String {
        switch store.activity {
        case .working(let stage): return stage
        case .failed(let reason): return reason
        case .idle:
            guard let last = store.snapshot?.lastSync else { return "Not synced yet. Keep the ring close and sync to pull its history." }
            return "Last synced \(last.formatted(.relative(presentation: .named)))."
        }
    }

    private var statusLineColor: Color {
        if case .failed = store.activity { Theme.red } else { Theme.text2 }
    }
}

/// The level as a battery outline that fills, the way the iPhone status bar draws it.
/// Red at 20% and below; the figure beside it carries the exact value.
struct BatteryGlyph: View {
    let percent: Double
    var width: CGFloat = 30

    var body: some View {
        let height = width * 0.46
        let level = min(max(percent / 100, 0), 1)
        HStack(spacing: 1.5) {
            RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                .strokeBorder(Theme.text3, lineWidth: 1)
                .frame(width: width, height: height)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
                        .fill(percent <= 20 ? Theme.red : Theme.text1)
                        .frame(width: max(2, (width - 4) * level), height: height - 4)
                        .padding(2)
                }
            Capsule().fill(Theme.text3).frame(width: 2, height: height * 0.36)
        }
        .accessibilityHidden(true)
    }
}

/// The four top-level destinations. Outline icons in both states, as in sleepypod.
struct MainTabs: View {
    /// `-tab heart` on the command line opens a given tab, for screenshots.
    @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "sleep"

    var body: some View {
        TabView(selection: $tab) {
            Tab("Sleep", systemImage: "moon", value: "sleep") { SleepScreen() }
            Tab("Heart", systemImage: "heart", value: "heart") { HeartScreen() }
            Tab("Activity", systemImage: "figure.walk", value: "activity") { ActivityScreen() }
            Tab("Ring", systemImage: "circle.circle", value: "ring") { RingScreen() }
        }
        .environment(\.symbolVariants, .none)
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: tab) { Haptics.tap() }
    }
}

extension RingMeasurement {
    var title: String {
        switch self {
        case .daytimeHeartRate: "Daytime heart rate"
        case .bloodOxygen: "Blood oxygen"
        case .realSteps: "Step counting"
        case .exerciseHeartRate: "Workout heart rate"
        case .cardioPpg: "Pulse waveform"
        }
    }

    var detail: String {
        switch self {
        case .daytimeHeartRate: "Heart rate through the day"
        case .bloodOxygen: "SpO2 while you sleep"
        case .realSteps: "Counts steps on the ring, so they aren't estimated"
        case .exerciseHeartRate: "Heart rate during workouts; turns step counting on"
        case .cardioPpg: "Raw pulse signal, used for cardiovascular age"
        }
    }
}

/// What the ring measures in the background, with a switch for each. The states come from
/// the ring itself, so they are only as fresh as the last time it was asked.
struct MeasurementsSection: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        GroupedSection("MEASUREMENTS") {
            if let statuses = store.measurements {
                GroupedCard {
                    ForEach(statuses, id: \.measurement) { status in
                        row(status)
                    }
                }
                HStack(spacing: 10) {
                    if statuses.contains(where: { $0.state == .off }) {
                        Button("Turn everything on") { Task { await store.enableAllMeasurements() } }
                            .buttonStyle(GlassButtonStyle())
                    }
                    Button("Check the ring") { Task { await store.readMeasurements() } }
                        .buttonStyle(GlassButtonStyle())
                }
                .disabled(store.isBusy)
                .padding(.top, 4)
            } else {
                Text("A ring paired with sleepywear starts with most measurements switched off. Ask the ring what it's running, or turn everything on.")
                    .font(.callout).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .cardStyle()
                HStack(spacing: 10) {
                    Button("Turn everything on") { Task { await store.enableAllMeasurements() } }
                        .buttonStyle(GlassButtonStyle())
                    Button("Check the ring") { Task { await store.readMeasurements() } }
                        .buttonStyle(GlassButtonStyle())
                }
                .disabled(store.isBusy)
                .padding(.top, 4)
            }
            Text("Changes are sent to the ring over Bluetooth, so keep it close. New data shows after the ring has measured and you've synced.")
                .font(.caption).foregroundStyle(Theme.text3)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func row(_ status: MeasurementStatus) -> some View {
        if status.state == .unavailable {
            SettingsRow(status.measurement.title, subtitle: status.measurement.detail, height: 60) {
                RowValue("Not on this ring")
            }
            .accessibilityElement(children: .combine)
        } else {
            Toggle(isOn: Binding(get: { status.state == .on },
                                 set: { on in Task { await store.setMeasurement(status.measurement, on: on) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.measurement.title).font(.callout).foregroundStyle(Theme.text1)
                    Text(status.measurement.detail).font(.caption).foregroundStyle(Theme.text2)
                }
            }
            .tint(Theme.green)
            .disabled(store.isBusy)
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
        }
    }
}

import SleepywearCore
import SwiftUI

struct RingScreen: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        DataScreen(title: "Ring", showsSettings: true) {
            deviceCard
            syncCard
            if let device = store.data?.summary.device, let battery = device.batteryPct {
                batteryCard(battery, history: device.batteryHistory ?? [])
            }
            MeasurementsSection()
            storedCard
        }
    }

    private var deviceCard: some View {
        HStack(spacing: 14) {
            RingMark(size: 56, syncing: store.isBusy, progress: store.syncProgress, lastSync: store.lastSyncStats)
            VStack(alignment: .leading, spacing: 4) {
                Text("Oura ring").font(.headline).foregroundStyle(Theme.text1)
                HStack(spacing: 6) {
                    BluetoothGlyph().stroke(Theme.text2, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 12, height: 12).accessibilityHidden(true)
                    Eyebrow(deviceStatus).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .dataCard()
        .accessibilityElement(children: .combine)
    }

    private var deviceStatus: String {
        switch store.activity {
        case .working(let stage): return "CONNECTED · \(stage.trimmingCharacters(in: CharacterSet(charactersIn: "…")).uppercased())"
        case .failed: return "NOT CONNECTED · NEEDS ATTENTION"
        case .idle where store.isDemo:
            return "SAMPLE DATA · NO RING CONNECTED"
        case .idle:
            let paired = store.pairedAt.map { Calendar.current.isDateInToday($0) ? "PAIRED TODAY" : "PAIRED \($0.formatted(.dateTime.month(.abbreviated).day()).uppercased())" }
            return [paired, store.serial].compactMap { $0 }.joined(separator: " · ").ifEmpty("PAIRED")
        }
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("SYNC").accessibilityAddTraits(.isHeader)
            Text(syncTitle).font(.headline).foregroundStyle(Theme.text1).padding(.top, 8)
            if let stats = syncStats {
                FigureNote(stats).padding(.top, 4)
            }
            if case .failed(let reason) = store.activity {
                Text(reason).font(.footnote).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            Button {
                Task { await store.sync() }
            } label: {
                BusyLabel(title: "Sync now", busyTitle: "Syncing…", isBusy: store.isBusy)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(store.isBusy)
            .padding(.top, 14)
            Text("sleepywear syncs when you open it. Pull down on any tab to sync again.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .dataCard()
    }

    private var syncTitle: String {
        if case .working(let stage) = store.activity { return stage }
        guard let last = store.snapshot?.lastSync else { return "Not synced yet" }
        let when = Calendar.current.isDateInToday(last) ? Format.clock(last) : last.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "Last synced \(when)"
    }

    private var syncStats: String? {
        guard let stats = store.lastSyncStats else { return nil }
        let seconds = stats.seconds < 60 ? "\(Int(stats.seconds.rounded())) s" : "\(Int(stats.seconds / 60)) min"
        return "\(seconds) · \(stats.events.formatted()) \(stats.events == 1 ? "reading" : "readings")"
    }

    private func batteryCard(_ percent: Double, history: [[Double]]) -> some View {
        let points = history.compactMap { $0.count == 2 ? VitalPoint(date: Date(timeIntervalSince1970: $0[0]), value: $0[1]) : nil }
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow("BATTERY").accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: 10) {
                Figure(Format.number(percent))
                BatteryGlyph(percent: percent)
            }
            .padding(.top, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery")
            .accessibilityValue("\(Int(percent)) percent")
            FigureNote("%").padding(.top, 4)
            if points.count > 1 {
                BatteryChart(points: points).padding(.top, 14)
            }
        }
        .dataCard()
    }

    private var storedCard: some View {
        let summary = store.data?.summary
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow("STORED ON THIS IPHONE").accessibilityAddTraits(.isHeader)
            RowStack {
                ValueRow("Nights", value: (summary?.mainNights.count ?? 0).formatted())
                ValueRow("Readings", value: (store.snapshot?.totalEvents ?? 0).formatted())
                ValueRow("Activity days", value: (summary?.activityDays.count ?? 0).formatted())
                ValueRow("Size on this iPhone", value: ByteCountFormatter.string(fromByteCount: store.databaseBytes, countStyle: .file))
                ValueRow(title: "iCloud backup") { CloudStatusLabel() }
                NavigationLink {
                    RawDataView()
                } label: {
                    HStack {
                        Text("Raw data").font(.body).foregroundStyle(Theme.text1)
                        Spacer(minLength: 8)
                        Eyebrow("EVERY EVENT · EXPORT")
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .dataCard()
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// Where the iCloud copy of the data stands, as a short mono status.
struct CloudStatusLabel: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        switch (store.backsUpToCloud, store.cloud) {
        case (false, _): StatusLabel(text: "OFF", systemImage: "icloud.slash")
        case (_, .unknown): StatusLabel(text: "AFTER NEXT SYNC", systemImage: "icloud")
        case (_, .unavailable): StatusLabel(text: "ICLOUD IS OFF", systemImage: "icloud.slash")
        case (_, .backingUp): StatusLabel(text: "BACKING UP", systemImage: "arrow.clockwise.icloud")
        case (_, .restoring): StatusLabel(text: "RESTORING", systemImage: "arrow.clockwise.icloud")
        case (_, .backedUp(let date)):
            StatusLabel(text: "UP TO DATE · \(Calendar.current.isDateInToday(date) ? Format.clock(date) : date.formatted(.dateTime.month(.abbreviated).day()))".uppercased())
        case (_, .failed): StatusLabel(text: "COULDN'T BACK UP", systemImage: "exclamationmark.icloud", color: Theme.danger)
        }
    }
}

/// The Bluetooth rune, drawn to sit beside mono text (SF Symbols has none).
struct BluetoothGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(7, 7.5))
        path.addLine(to: p(17, 16.5))
        path.addLine(to: p(12, 20.5))
        path.addLine(to: p(12, 3.5))
        path.addLine(to: p(17, 7.5))
        path.addLine(to: p(7, 16.5))
        return path
    }
}

/// Charge over the synced history, 0 to 100, breaking where the ring wasn't synced.
struct BatteryChart: View {
    let points: [VitalPoint]

    var body: some View {
        Canvas { context, size in
            guard let first = points.first, let last = points.last else { return }
            let scale = TimeScale(domain: first.date...max(last.date, first.date.addingTimeInterval(60)), x0: 2, x1: size.width - 4)
            let y = ValueScale(low: 0, high: 100, top: 1, bottom: 70)
            context.horizontalLine(at: 0.5, from: 0, to: size.width, color: Theme.grid)
            context.horizontalLine(at: 70.5, from: 0, to: size.width, color: Theme.grid)
            context.draw(ChartText.axis("100"), at: CGPoint(x: size.width, y: 10), anchor: .trailing)
            context.draw(ChartText.axis("0"), at: CGPoint(x: size.width, y: 62), anchor: .trailing)
            context.hatchGaps(VitalPoint.gaps(points, in: first.date...last.date), scale: scale, top: 1, bottom: 70)
            context.strokeRuns(VitalPoint.runs(points).map { $0.map { CGPoint(x: scale.x($0.date), y: y.y($0.value)) } },
                               color: Theme.text1)
            context.ringDot(at: CGPoint(x: scale.x(last.date), y: y.y(last.value)), color: Theme.text1, radius: 3.5, width: 1.8)
            context.draw(ChartText.axis(NightlyTrendChart.dayLabel(first.date)), at: CGPoint(x: 0, y: 82), anchor: .leading)
            context.draw(ChartText.axis(Calendar.current.isDateInToday(last.date) ? "TODAY" : NightlyTrendChart.dayLabel(last.date)),
                         at: CGPoint(x: size.width, y: 82), anchor: .trailing)
        }
        .frame(height: 88)
        .accessibilityElement()
        .accessibilityLabel("Battery level since \(first)")
        .accessibilityValue("Now \(Int(points.last?.value ?? 0)) percent")
    }

    private var first: String { points.first.map { $0.date.formatted(.dateTime.month(.wide).day()) } ?? "" }
}

/// The level as a battery outline that fills, the way the iPhone status bar draws it.
/// Red at 20% and below; the figure beside it carries the exact value.
struct BatteryGlyph: View {
    let percent: Double

    var body: some View {
        let level = min(max(percent / 100, 0), 1)
        HStack(spacing: 1.7) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Theme.text2, lineWidth: 1.5)
                .frame(width: 34, height: 18)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                        .fill(percent <= 20 ? Theme.danger : Theme.text1)
                        .frame(width: max(2, 28 * level), height: 12)
                        .padding(.leading, 3)
                }
            Capsule().fill(Theme.text2).frame(width: 3, height: 6)
        }
        .accessibilityHidden(true)
    }
}

/// The four top-level destinations, with sync on open.
struct MainTabs: View {
    @Environment(RingStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// `-tab heart` on the command line opens a given tab, for screenshots.
    @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "sleep"

    var body: some View {
        TabView(selection: $tab) {
            Tab("Sleep", systemImage: "moon", value: "sleep") { SleepScreen() }
            Tab("Heart", systemImage: "heart", value: "heart") { HeartScreen() }
            Tab("Activity", systemImage: "chart.bar", value: "activity") { ActivityScreen() }
            Tab("Ring", systemImage: "circle.circle", value: "ring") { RingScreen() }
        }
        .environment(\.symbolVariants, .none)
        .environment(\.selectTab) { tab = $0 }
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: tab) { Haptics.tap() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await syncIfStale() } }
            if phase == .background { store.scheduleBackgroundSync() }
        }
    }

    /// Opening the app reads the ring, unless it was read in the last few minutes.
    private func syncIfStale() async {
        if store.isDemo { return }
        if let last = store.snapshot?.lastSync, Date.now.timeIntervalSince(last) < 10 * 60 { return }
        await store.sync()
    }
}

extension RingMeasurement {
    var color: Color {
        switch self {
        case .daytimeHeartRate: Theme.red
        case .bloodOxygen: Theme.violet
        case .realSteps: Theme.green
        case .exerciseHeartRate: Theme.warm
        case .cardioPpg: Theme.cool
        }
    }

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
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("MEASUREMENTS ON THE RING").accessibilityAddTraits(.isHeader)
            if let statuses = store.measurements {
                RowStack {
                    ForEach(statuses, id: \.measurement) { status in
                        row(status)
                    }
                }
                .padding(.top, 6)
            } else {
                Text("A ring paired with sleepywear starts with most measurements switched off. Ask the ring what it's running, or turn everything on.")
                    .font(.subheadline).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            HStack(spacing: 10) {
                if store.measurements?.contains(where: { $0.state == .off }) ?? true {
                    Button("Turn all on") { Task { await store.enableAllMeasurements() } }
                        .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
                }
                Button("Check the ring") { Task { await store.readMeasurements() } }
                    .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
            }
            .disabled(store.isBusy)
            .padding(.top, 12)
            Text("Changes are sent to the ring over Bluetooth, so keep it close. A measurement that is off leaves its tiles and chart rows blank.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .dataCard()
    }

    @ViewBuilder
    private func row(_ status: MeasurementStatus) -> some View {
        let measurement = status.measurement
        if status.state == .unavailable {
            HStack(spacing: 10) {
                Swatch(color: measurement.color)
                Text(measurement.title).font(.body).foregroundStyle(Theme.text1)
                Spacer(minLength: 8)
                Eyebrow("NOT ON THIS RING")
            }
            .frame(minHeight: 52)
            .accessibilityElement(children: .combine)
        } else {
            Toggle(isOn: Binding(get: { status.state == .on },
                                 set: { on in Task { await store.setMeasurement(measurement, on: on) } })) {
                HStack(spacing: 10) {
                    Swatch(color: measurement.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(measurement.title).font(.body).foregroundStyle(Theme.text1)
                        Text(measurement.detail).font(.caption).foregroundStyle(Theme.text2)
                    }
                    Spacer(minLength: 8)
                    Eyebrow(status.state == .on ? "ON" : "OFF", color: Theme.text1).accessibilityHidden(true)
                }
            }
            .tint(Theme.text1)
            .disabled(store.isBusy)
            .frame(minHeight: 52)
            .padding(.vertical, 4)
        }
    }
}

import SwiftUI

extension EnvironmentValues {
    /// Switches the main tab bar to a tab (`"sleep"`, `"heart"`, `"activity"`, `"ring"`).
    @Entry var selectTab: (String) -> Void = { _ in }
}

extension View {
    /// Room under a tab's last card, so the tab bar, floating or minimised, never covers it.
    func tabBarClearance() -> some View { padding(.bottom, 96) }
}

/// The scaffold every data tab shares: large title, sync status, pull to sync, and the load states.
struct DataScreen<Content: View>: View {
    let title: String
    var showsSettings = false
    @ViewBuilder var content: Content
    @Environment(RingStore.self) private var store
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if store.isDemo { SampleDataBanner() }
                    if !showsSettings { SyncStatusBar() }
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
                .tabBarClearance()
            }
            #if DEBUG
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "scrollBottom") ? .bottom : .top)
            #endif
            .background(Theme.background)
            .navigationTitle(title)
            .refreshable { await store.sync() }
            .toolbar {
                if showsSettings {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsSheet() }
        }
    }
}

/// One line under the title saying how fresh the data is: synced, syncing (with progress), or failed with a retry.
struct SyncStatusBar: View {
    @Environment(RingStore.self) private var store
    @Environment(\.selectTab) private var selectTab

    var body: some View {
        Button {
            if case .failed = store.activity {
                Task { await store.sync() }
            } else {
                selectTab("ring")
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    glyph.frame(width: 15, height: 15)
                        .animation(.smooth, value: store.isBusy)
                    Eyebrow(text, color: failed ? Theme.text1 : Theme.text2)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if failed {
                        Text("Retry").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                            .padding(.horizontal, 14).frame(minHeight: 32)
                            .chromeSurface(Capsule(), interactive: false)
                    }
                }
                if let progress = store.syncProgress {
                    Capsule().fill(Theme.border1).frame(height: 2)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(Theme.text1).frame(width: proxy.size.width * progress)
                            }
                        }
                        .animation(.smooth, value: progress)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.capitalized)
        .accessibilityHint(failed ? "Retries the sync" : "Shows the ring and its last sync")
    }

    private var failed: Bool {
        if case .failed = store.activity { true } else { false }
    }

    @ViewBuilder private var glyph: some View {
        switch store.activity {
        case .working: SyncBand(lineWidth: 1.6, progress: store.syncProgress).transition(.scale.combined(with: .opacity))
        case .failed: Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.text1)
        case .idle: Image(systemName: "checkmark.circle").font(.system(size: 12)).foregroundStyle(Theme.text2)
        }
    }

    private var text: String {
        switch store.activity {
        case .working(let stage):
            let stage = stage.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            return store.syncProgress.map { "\(stage) · \(Int($0 * 100))%" }?.uppercased() ?? stage.uppercased()
        case .failed(let reason):
            return "SYNC FAILED · \(reason)".uppercased()
        case .idle:
            var parts: [String] = []
            if let last = store.snapshot?.lastSync {
                parts.append("SYNCED \(Calendar.current.isDateInToday(last) ? Format.clock(last) : last.formatted(.dateTime.month(.abbreviated).day()))")
            } else {
                parts.append("NOT SYNCED YET")
            }
            if let battery = store.data?.summary.device?.batteryPct {
                parts.append("RING \(Int(battery.rounded()))%")
            }
            return parts.joined(separator: " · ").uppercased()
        }
    }
}

/// Says the figures on screen are made up, with the way out.
struct SampleDataBanner: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        HStack(spacing: 10) {
            Swatch(color: Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow("SAMPLE DATA", color: Theme.text1)
                Text("Made-up nights and days, to show what a ring fills in.").font(.footnote).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Exit") { store.exitDemo() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .chromeSurface(Capsule(), interactive: false)
                .accessibilityLabel("Exit sample data")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 18)
    }
}

/// The band while the ring syncs: progress fills it clockwise from the top, a comet with a fading tail
/// laps it, and with `pulses` on, rings spread out from it like readings leaving the ring.
/// `radius` is the band's centreline; nil fits the band to the frame.
struct SyncBand: View {
    var lineWidth: CGFloat
    var progress: Double?
    var radius: CGFloat?
    var pulses = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2
                let r = radius ?? outer - lineWidth
                let top = -Double.pi / 2
                func circle(_ r: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                }
                func arc(_ a0: Double, _ a1: Double) -> Path {
                    Path { $0.addArc(center: center, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false) }
                }

                if pulses && !reduceMotion {
                    for i in 0..<3 {
                        let phase = (t / 2.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        let spread = 1 - (1 - phase) * (1 - phase)
                        context.stroke(circle(r + (outer - r) * spread),
                                       with: .color(Theme.text1.opacity(0.28 * (1 - phase))), lineWidth: 1)
                    }
                }

                context.stroke(circle(r), with: .color(Theme.track), lineWidth: lineWidth)
                if let progress, progress > 0 {
                    context.stroke(arc(top, top + 2 * .pi * min(progress, 1)), with: .color(Theme.text2),
                                   style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                }

                // The comet surges and eases once a lap so it reads as alive rather than mechanical.
                let lap = (t / 1.4).truncatingRemainder(dividingBy: 1)
                let head = reduceMotion ? top : top + 2 * .pi * (lap + 0.06 * sin(2 * .pi * lap))
                let segments = 18
                let tail = Double.pi * 0.85
                for k in 0..<segments {
                    let fade = pow(1 - Double(k) / Double(segments), 1.8)
                    context.stroke(arc(head - tail * Double(k + 1) / Double(segments), head - tail * Double(k) / Double(segments)),
                                   with: .color(Theme.text1.opacity(fade)), lineWidth: lineWidth)
                }
                let tip = CGPoint(x: center.x + r * cos(head), y: center.y + r * sin(head))
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: lineWidth * 1.2))
                    glow.fill(Path(ellipseIn: CGRect(x: tip.x - lineWidth * 1.4, y: tip.y - lineWidth * 1.4,
                                                     width: lineWidth * 2.8, height: lineWidth * 2.8)),
                              with: .color(Theme.text1.opacity(0.6)))
                }
                context.fill(Path(ellipseIn: CGRect(x: tip.x - lineWidth * 0.6, y: tip.y - lineWidth * 0.6,
                                                    width: lineWidth * 1.2, height: lineWidth * 1.2)),
                             with: .color(Theme.text1))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A card that stands in for a section with nothing to show yet.
struct EmptyStateCard: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).foregroundStyle(Theme.text1)
            Text(message).font(.subheadline).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .dataCard()
        .accessibilityElement(children: .combine)
    }
}

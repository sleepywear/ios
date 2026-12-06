import SwiftUI

extension EnvironmentValues {
    /// Switches the main tab bar to a tab (`"sleep"`, `"heart"`, `"activity"`, `"ring"`).
    @Entry var selectTab: (String) -> Void = { _ in }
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
                .padding(.bottom, 24)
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
        case .working: SpinnerArc()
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

/// A quarter arc that turns, for work under way.
struct SpinnerArc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        Circle().trim(from: 0, to: 0.25)
            .stroke(Theme.text2, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .padding(2)
            .rotationEffect(.degrees(turning && !reduceMotion ? 360 : 0))
            .animation(reduceMotion ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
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

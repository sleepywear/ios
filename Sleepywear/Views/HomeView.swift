import SwiftUI

struct HomeView: View {
    @Environment(RingStore.self) private var store
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ringCard
                    Button {
                        Task { await store.sync() }
                    } label: {
                        BusyLabel(title: "Sync now", busyTitle: "Syncing…", isBusy: store.isBusy)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.isBusy)
                    if let snapshot = store.snapshot, !snapshot.counts.isEmpty {
                        dataSection(snapshot)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Theme.background)
            .navigationTitle("sleepywear")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsSheet() }
        }
    }

    private var ringCard: some View {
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

    private func dataSection(_ snapshot: RingSnapshot) -> some View {
        GroupedSection("ON THIS IPHONE") {
            GroupedCard {
                SettingsRow("All events") { RowValue(snapshot.totalEvents.formatted(), mono: true, color: Theme.text1) }
                ForEach(snapshot.counts.prefix(8)) { entry in
                    SettingsRow(entry.kind.replacingOccurrences(of: "_", with: " ")) {
                        RowValue(entry.count.formatted(), mono: true)
                    }
                }
            }
        }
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

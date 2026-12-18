import SwiftUI

/// What sleepywear writes to Apple Health and why, shown before Health's own permission sheet.
/// Sample data shows the same screen and asks the same way, but never writes.
struct HealthAccessView: View {
    @Environment(RingStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var requesting = false
    @State private var denied = HealthSync.isDenied
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "heart").font(.system(size: 24)).foregroundStyle(Theme.red)
                        .frame(width: 56, height: 56)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Theme.border2, lineWidth: 1))
                        .accessibilityHidden(true)
                    Text("Write to Apple Health").font(.system(size: titleSize, weight: .bold)).tracking(-0.5)
                    Text("Your ring's sleep, heart and activity readings can sit in Health beside the rest of your health data, where Health's charts and the other apps you allow can use them. After every sync, sleepywear writes what's new.")
                        .font(.subheadline).foregroundStyle(Theme.text2).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("sleepywear only writes: it never reads your Health data. It has no account and no server, so nothing goes to its developers or anyone else.")
                        .font(.footnote).foregroundStyle(Theme.text2).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
                VStack(alignment: .leading, spacing: 16) {
                    GroupedSection("WRITES") {
                        GroupedCard {
                            SettingsRow("Sleep", subtitle: "Time in bed, and deep, core, REM and awake", icon: "bed.double", height: 56)
                            SettingsRow("Heart rate", subtitle: "Through the night, and the last day's readings", icon: "heart", height: 56)
                            SettingsRow("Resting heart rate", subtitle: "One a night", icon: "heart.text.square", height: 56)
                            SettingsRow("Blood oxygen", subtitle: "Through the night", icon: "drop", height: 56)
                            SettingsRow("Respiratory rate", subtitle: "Through the night", icon: "lungs", height: 56)
                            SettingsRow("Steps, active energy, distance", subtitle: "One total a day", icon: "figure.walk", height: 56)
                        }
                    }
                    Text("HRV isn't written: the ring measures RMSSD, and Health only holds SDNN, a different measure.")
                        .font(.footnote).foregroundStyle(Theme.text2).padding(.horizontal, 16)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.writesToHealth {
                        status
                    } else if denied {
                        deniedNote
                    } else {
                        allowButton.padding(.top, 8)
                    }
                    if store.isDemo {
                        Text("Sample data is never written to Health. Pair a ring to write your own.")
                            .font(.footnote).foregroundStyle(Theme.text2).padding(.horizontal, 16)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
        .navigationTitle("Apple Health").navigationBarTitleDisplayMode(.inline)
        .onAppear { denied = HealthSync.isDenied }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupedSection("SYNC") {
                GroupedCard {
                    SettingsRow("Write after every sync") {
                        Toggle("Write after every sync", isOn: Binding(get: { store.writesToHealth },
                                                                       set: { if !$0 { store.stopWritingToHealth() } }))
                            .labelsHidden()
                    }
                    SettingsRow("Last written", icon: "clock") {
                        RowValue(store.healthWrittenAt?.formatted(date: .abbreviated, time: .shortened) ?? "Never", mono: true)
                    }
                    Button {
                        Haptics.tap()
                        Task { await store.writeToHealth() }
                    } label: {
                        SettingsRow(store.isWritingHealth ? "Writing…" : "Write now", icon: "arrow.triangle.2.circlepath") {
                            if store.isWritingHealth { ProgressView() }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isWritingHealth || store.isDemo || store.data == nil)
                }
            }
            if let problem = store.healthProblem {
                Text(problem).font(.footnote).foregroundStyle(Theme.danger).padding(.horizontal, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Turning this off keeps what's already in Health. To remove it, open Health, tap your picture, then Apps › sleepywear.")
                .font(.footnote).foregroundStyle(Theme.text2).padding(.horizontal, 16)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var allowButton: some View {
        Button {
            Haptics.tap()
            requesting = true
            Task {
                await store.startWritingToHealth()
                denied = HealthSync.isDenied
                if store.healthProblem == nil && !denied { Haptics.success() } else { Haptics.failure() }
                requesting = false
            }
        } label: {
            BusyLabel(title: "Continue", busyTitle: "Continuing…", isBusy: requesting)
        }
        .buttonStyle(PrimaryButtonStyle()).disabled(requesting)
    }

    /// iOS shows the Health sheet once; after a refusal the only way back in is the Settings app.
    private var deniedNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Health access is off for sleepywear. Turn it on in Settings › Privacy & Security › Health › sleepywear.")
                .font(.footnote).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") {
                Haptics.tap()
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.top, 8)
    }
}

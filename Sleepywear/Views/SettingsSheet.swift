import LocalAuthentication
import OuraCore
import SwiftUI

struct SettingsSheet: View {
    @Environment(RingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var keyVisible = false
    @State private var copied = false
    @State private var confirmingReset = false
    @State private var confirmingForget = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    section("RING") {
                        RowStack {
                            ValueRow("Name", value: "Oura ring")
                            ValueRow("Serial", value: (store.isDemo ? store.snapshot?.serial : store.serial) ?? "After first sync")
                            if let hardware = store.snapshot?.hardware { ValueRow("Model", value: hardware) }
                            if let firmware = store.snapshot?.firmware { ValueRow("Firmware", value: firmware) }
                            if let paired = store.pairedAt { ValueRow("Paired", value: paired.formatted(date: .abbreviated, time: .omitted)) }
                        }
                        .padding(.horizontal, 16)
                        .cardSurface()
                    }
                    if let keyHex = store.keyHex {
                        section("PAIRING KEY") {
                            VStack(alignment: .leading, spacing: 0) {
                                KeyGroupsGrid(keyHex: keyHex, masked: !keyVisible)
                                HStack(spacing: 10) {
                                    Button {
                                        if keyVisible { keyVisible = false } else { Task { await reveal() } }
                                    } label: {
                                        Label(keyVisible ? "Hide" : "Reveal", systemImage: keyVisible ? "eye.slash" : "eye")
                                    }
                                    Button {
                                        UIPasteboard.general.string = keyHex
                                        Haptics.tap()
                                        copied = true
                                    } label: {
                                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    }
                                }
                                .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
                                .padding(.top, 14)
                                Text("Anyone with this key and the ring nearby can read it. Revealing asks for Face ID.")
                                    .font(.footnote).foregroundStyle(Theme.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 12)
                            }
                            .dataCard()
                        }
                    }
                    if !store.isDemo {
                        section("SYNC") {
                            VStack(alignment: .leading, spacing: 0) {
                                Toggle(isOn: Binding(get: { store.syncsInBackground }, set: { store.syncsInBackground = $0 })) {
                                    HStack {
                                        Text("Sync in the background").font(.body).foregroundStyle(Theme.text1)
                                        Spacer(minLength: 8)
                                        Eyebrow(store.syncsInBackground ? "ON" : "OFF", color: Theme.text1).accessibilityHidden(true)
                                    }
                                }
                                .tint(Theme.text1)
                                .frame(minHeight: 52)
                                Text("Lets iOS wake sleepywear a few times a day to read the ring, so your data is ready when you open it. Each sync keeps Bluetooth busy for up to a minute, which uses battery on this iPhone and, more noticeably, on the ring. Off, it syncs only when you open the app.")
                                    .font(.footnote).foregroundStyle(Theme.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 6).padding(.bottom, 14)
                            }
                            .padding(.horizontal, 16)
                            .cardSurface()
                        }
                    }
                    section("ICLOUD") {
                        VStack(alignment: .leading, spacing: 0) {
                            RowStack {
                                ValueRow(title: "Pairing key", height: 52) { StatusLabel(text: "IN ICLOUD KEYCHAIN") }
                                ValueRow(title: "Data backup", height: 52) { CloudStatusLabel() }
                                Toggle(isOn: Binding(get: { store.backsUpToCloud }, set: { store.backsUpToCloud = $0 })) {
                                    HStack {
                                        Text("Back up to iCloud").font(.body).foregroundStyle(Theme.text1)
                                        Spacer(minLength: 8)
                                        Eyebrow(store.backsUpToCloud ? "ON" : "OFF", color: Theme.text1).accessibilityHidden(true)
                                    }
                                }
                                .tint(Theme.text1)
                                .frame(minHeight: 52)
                            }
                            Toggle(isOn: Binding(get: { store.keepsExportFolder }, set: { store.keepsExportFolder = $0 })) {
                                HStack {
                                    Text("Keep a files folder").font(.body).foregroundStyle(Theme.text1)
                                    Spacer(minLength: 8)
                                    Eyebrow(store.keepsExportFolder ? "ON" : "OFF", color: Theme.text1).accessibilityHidden(true)
                                }
                            }
                            .tint(Theme.text1)
                            .frame(minHeight: 52)
                            if store.keepsExportFolder { ExportFolderDetail() }
                            Text("Your data goes to your own iCloud and nowhere else. sleepywear has no account and no server. The files folder holds the database and CSVs of your nights, their readings and your days, rewritten after every sync, for other apps to read.")
                                .font(.footnote).foregroundStyle(Theme.text2)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6).padding(.bottom, 14)
                        }
                        .padding(.horizontal, 16)
                        .cardSurface()
                    }
                    if !store.isDemo && HealthSync.isAvailable {
                        section("APPLE HEALTH") {
                            VStack(alignment: .leading, spacing: 0) {
                                Toggle(isOn: Binding(get: { store.writesToHealth }, set: { store.writesToHealth = $0 })) {
                                    HStack {
                                        Text("Write to Apple Health").font(.body).foregroundStyle(Theme.text1)
                                        Spacer(minLength: 8)
                                        Eyebrow(store.writesToHealth ? "ON" : "OFF", color: Theme.text1).accessibilityHidden(true)
                                    }
                                }
                                .tint(Theme.text1)
                                .frame(minHeight: 52)
                                if store.writesToHealth {
                                    if let problem = store.healthProblem {
                                        Text(problem).font(.footnote).foregroundStyle(Theme.danger)
                                            .fixedSize(horizontal: false, vertical: true)
                                    } else {
                                        ValueRow("Updated", value: store.healthWrittenAt.map(Format.clock) ?? "After next sync")
                                    }
                                }
                                Text("After every sync, your sleep and its stages, heart rate, resting heart rate, blood oxygen, breathing, steps, active energy and distance go to Health. sleepywear reads nothing from Health. HRV isn't written: the ring measures RMSSD, and Health only holds SDNN.")
                                    .font(.footnote).foregroundStyle(Theme.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 6).padding(.bottom, 14)
                            }
                            .padding(.horizontal, 16)
                            .cardSurface()
                        }
                    }
                    if !store.isDemo {
                        section("YOU") { BodyProfileEditor() }
                    }
                    section("SLEEP STAGE MODELS") { StageModelsSection() }
                    if store.isDemo {
                        section("SAMPLE DATA") {
                            Button {
                                store.exitDemo()
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Exit sample data").font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                                    Text("Back to pairing a ring. Nothing here was real, and nothing is kept.")
                                        .font(.footnote).foregroundStyle(Theme.text2)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .cardSurface()
                        }
                    } else {
                        section("DANGER ZONE") {
                            RowStack {
                                dangerRow("Forget this ring", systemImage: "trash",
                                          detail: "Removes the key from iCloud Keychain and the ring's data from this iPhone.") { confirmingForget = true }
                                dangerRow("Factory-reset ring", systemImage: "exclamationmark.triangle",
                                          detail: "Erases the ring so it can be paired again. Anything not yet synced is lost.") { confirmingReset = true }
                            }
                            .padding(.horizontal, 16)
                            .cardSurface()
                            .disabled(store.isBusy)
                        }
                    }
                    section("ABOUT") {
                        RowStack {
                            ValueRow("Version", value: Self.version)
                            ValueRow("Ring core", value: coreVersion())
                            NavigationLink {
                                MethodsView()
                            } label: {
                                HStack {
                                    Text("Methods & sources").font(.body).foregroundStyle(Theme.text1)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .cardSurface()
                    }
                    Text("sleepywear is free software under the GNU AGPL v3. The ring core is built on open_oura and open_health, MIT licensed. Not affiliated with Oura.")
                        .font(.caption).foregroundStyle(Theme.text2)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .alert("Factory-reset \(store.serial ?? "the ring")?", isPresented: $confirmingReset) {
                Button("Wipe the ring", role: .destructive) {
                    dismiss()
                    Task { await store.factoryReset() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This erases the ring's pairing key, its Bluetooth bonds and anything it hasn't synced yet. It can't be undone. You can pair the ring again afterwards.")
            }
            .alert("Forget this ring?", isPresented: $confirmingForget) {
                Button("Delete key and data", role: .destructive) {
                    store.forget()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the key from iCloud Keychain on all your devices. The ring stays locked to that key, so unless you have it saved somewhere else, only a factory reset from the dock will get you back in.")
            }
        }
        .presentationBackground(Theme.background)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(title).padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func dangerRow(_ title: String, systemImage: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: systemImage).font(.body.weight(.semibold)).foregroundStyle(Theme.danger)
                Text(detail).font(.footnote).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The key is shown only after Face ID (or the passcode) confirms the owner is holding the phone.
    private func reveal() async {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            keyVisible = true
            return
        }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Show your ring's pairing key")) == true {
            keyVisible = true
        }
    }

    private static let version: String = {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }()
}

/// Age, sex, height and weight: what resting energy, active energy and walking distance scale to.
struct BodyProfileEditor: View {
    @Environment(RingStore.self) private var store
    @State private var draft = BodyProfile()
    @State private var loaded = false

    var body: some View {
        let metric = Locale.current.measurementSystem == .metric
        VStack(alignment: .leading, spacing: 0) {
            RowStack {
                Picker(selection: $draft.sex) {
                    Text("Female").tag(BodyProfile.Sex.female)
                    Text("Male").tag(BodyProfile.Sex.male)
                    Text("Other").tag(BodyProfile.Sex.other)
                } label: {
                    Text("Sex").foregroundStyle(Theme.text1)
                }
                .tint(Theme.text2)
                .frame(minHeight: 52)
                stepper("Age", value: $draft.age, in: 13...100, step: 1) { "\(Int($0))" }
                stepper("Height", value: $draft.heightM, in: 1.2...2.2, step: metric ? 0.01 : 0.0254) { meters in
                    metric ? "\(Int((meters * 100).rounded())) cm"
                        : { let inches = Int((meters / 0.0254).rounded()); return "\(inches / 12)′ \(inches % 12)″" }()
                }
                stepper("Weight", value: $draft.weightKg, in: 30...250, step: metric ? 1 : 0.4536) { kg in
                    metric ? "\(Int(kg.rounded())) kg" : "\(Int((kg / 0.4536).rounded())) lb"
                }
            }
            Text(store.bodyProfile == nil
                 ? "Until you set these, energy and distance assume a 35-year-old who is 170 cm and 70 kg. They stay on this iPhone."
                 : "Resting energy uses the Mifflin–St Jeor equation (Frankenfield 2005); distance uses a step of 43% of your height (Schantz 2022). These stay on this iPhone.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if draft != (store.bodyProfile ?? BodyProfile()) || store.bodyProfile == nil {
                Button("Save") { Task { await store.setBodyProfile(draft) } }
                    .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
                    .padding(.top, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .cardSurface()
        .onAppear {
            guard !loaded else { return }
            draft = store.bodyProfile ?? BodyProfile()
            loaded = true
        }
    }

    private func stepper(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                         format: @escaping (Double) -> String) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title).foregroundStyle(Theme.text1)
                Spacer(minLength: 8)
                Text(format(value.wrappedValue)).font(.mono(15, relativeTo: .body)).foregroundStyle(Theme.text1)
            }
        }
        .frame(minHeight: 52)
    }
}

/// Where the export folder is, with its path to copy and a way into Files.
private struct ExportFolderDetail: View {
    @Environment(RingStore.self) private var store
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = store.exportFolderProblem {
                Text(problem).font(.footnote).foregroundStyle(Theme.danger)
            } else if let folder = store.exportFolder {
                let inICloud = ExportFolder.isInICloud(folder.url)
                ValueRow("Location", value: inICloud ? "iCloud Drive › sleepywear" : "On My iPhone › sleepywear")
                ValueRow("Updated", value: Format.clock(folder.at))
                Text(macPath(folder.url, inICloud: inICloud))
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = macPath(folder.url, inICloud: inICloud)
                        Haptics.tap()
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy path", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    if let files = URL(string: "shareddocuments://" + folder.url.path(percentEncoded: true)) {
                        Button { UIApplication.shared.open(files) } label: { Label("Open in Files", systemImage: "folder") }
                    }
                }
                .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
            } else {
                Text("Writing it…").font(.footnote).foregroundStyle(Theme.text2)
            }
        }
        .padding(.bottom, 6)
    }

    /// On a Mac signed in to the same iCloud, the folder's path; on this iPhone's own storage, the Files location.
    private func macPath(_ url: URL, inICloud: Bool) -> String {
        inICloud ? "~/Library/Mobile Documents/iCloud~com~jonathanng~sleepywear/Documents" : url.path
    }
}

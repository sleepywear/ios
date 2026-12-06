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
                            Text("Your data goes to your own iCloud and nowhere else. sleepywear has no account and no server.")
                                .font(.footnote).foregroundStyle(Theme.text2)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6).padding(.bottom, 14)
                        }
                        .padding(.horizontal, 16)
                        .cardSurface()
                    }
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

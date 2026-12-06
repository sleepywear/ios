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
                VStack(alignment: .leading, spacing: 24) {
                    GroupedSection("RING") {
                        GroupedCard {
                            SettingsRow("Serial") { RowValue(store.serial ?? "Unknown until first sync", mono: store.serial != nil) }
                            if let hardware = store.snapshot?.hardware {
                                SettingsRow("Hardware") { RowValue(hardware, mono: true) }
                            }
                            if let firmware = store.snapshot?.firmware {
                                SettingsRow("Firmware") { RowValue(firmware, mono: true) }
                            }
                        }
                    }
                    if let keyHex = store.keyHex {
                        GroupedSection("PAIRING KEY") {
                            GroupedCard {
                                Button { keyVisible.toggle() } label: {
                                    SettingsRow(keyVisible ? KeyFormat.grouped(keyHex) : "Show key",
                                                icon: keyVisible ? "eye.slash" : "eye",
                                                titleFont: keyVisible ? .mono(13, relativeTo: .footnote) : .callout,
                                                verticalPadding: 12)
                                }
                                Button {
                                    UIPasteboard.general.string = keyHex
                                    Haptics.tap()
                                    copied = true
                                } label: {
                                    SettingsRow(copied ? "Copied" : "Copy key", icon: "doc.on.doc")
                                }
                            }
                            .buttonStyle(.plain)
                            Text("Kept in iCloud Keychain, end-to-end encrypted, so your other iPhones can use this ring without pairing again.")
                                .font(.caption).foregroundStyle(Theme.text3)
                                .padding(.horizontal, 16)
                        }
                    }
                    GroupedSection("ICLOUD") {
                        GroupedCard {
                            SettingsRow("Pairing key", icon: "key") { RowValue("iCloud Keychain") }
                            SettingsRow("Ring data", icon: "icloud") { RowValue(cloudValue) }
                        }
                        Text("Your ring's history is copied to your private iCloud after each sync, so a new iPhone starts with it.")
                            .font(.caption).foregroundStyle(Theme.text3)
                            .padding(.horizontal, 16)
                    }
                    GroupedSection("DANGER") {
                        GroupedCard {
                            Button { confirmingReset = true } label: {
                                SettingsRow("Factory-reset the ring", subtitle: "Wipes the ring so it can be paired again",
                                            icon: "exclamationmark.triangle", iconColor: Theme.red, height: 60)
                            }
                            .disabled(store.isBusy)
                            Button { confirmingForget = true } label: {
                                SettingsRow("Forget this ring", subtitle: "Deletes the key from iCloud and the data from this iPhone",
                                            icon: "trash", iconColor: Theme.red, height: 60)
                            }
                            .disabled(store.isBusy)
                        }
                        .buttonStyle(.plain)
                    }
                    GroupedSection("ABOUT") {
                        GroupedCard {
                            SettingsRow("Version") { RowValue(Self.version, mono: true) }
                            SettingsRow("Ring core") { RowValue(coreVersion(), mono: true) }
                        }
                    }
                    Text("sleepywear is free software under the GNU AGPL v3. The ring core is built on open_oura and open_health, MIT licensed. Not affiliated with Oura.")
                        .font(.caption).foregroundStyle(Theme.text3)
                        .padding(.horizontal, 16)
                }
                .padding(.horizontal, 20)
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

    private var cloudValue: String {
        switch store.cloud {
        case .unknown: "Backs up after sync"
        case .unavailable: "iCloud is off"
        case .backingUp: "Backing up…"
        case .restoring: "Restoring…"
        case .backedUp(let date): "Backed up \(date.formatted(.relative(presentation: .named)))"
        case .failed: "Couldn't back up"
        }
    }

    private static let version: String = {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }()
}

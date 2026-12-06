import SwiftUI

/// The ring glyph inside two discovery circles; the arc turns while a ring is being looked for.
struct RingDiscoveryMark: View {
    var scanning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    var body: some View {
        ZStack {
            Circle().stroke(Theme.border1, lineWidth: 1).frame(width: 220, height: 220)
            Circle().stroke(Theme.border2, lineWidth: 1).frame(width: 156, height: 156)
            RingMark(size: 92)
            if scanning {
                Circle().trim(from: 0, to: 0.2).stroke(Theme.icon, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 156, height: 156).rotationEffect(.degrees(rotating && !reduceMotion ? 360 : 0))
                    .onAppear { rotating = true }
                    .onDisappear { rotating = false }
                    .animation(reduceMotion ? nil : .linear(duration: 2).repeatForever(autoreverses: false), value: rotating)
            }
        }
        .frame(width: 220, height: 220)
        .accessibilityHidden(true)
    }
}

/// sleepywear's mark: a band on a rounded tile, the sibling of sleepypod's square.
struct RingMark: View {
    var size: CGFloat = 48

    var body: some View {
        Circle().strokeBorder(Theme.text1, lineWidth: size * 0.085)
            .frame(width: size * 0.46, height: size * 0.46)
            .frame(width: size, height: size)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).stroke(Theme.border2, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

struct WelcomeView: View {
    @Environment(RingStore.self) private var store
    @State private var enteringKey = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            RingDiscoveryMark(scanning: store.isBusy)
            VStack(spacing: 10) {
                Eyebrow(statusEyebrow)
                Text("sleepywear").font(.largeTitle.weight(.semibold)).foregroundStyle(Theme.text1)
                Text(statusBody)
                    .font(.callout).foregroundStyle(statusColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 36)
            .padding(.horizontal, 32)
            Spacer(minLength: 24)
            VStack(spacing: 12) {
                Button {
                    Task { await store.pair() }
                } label: {
                    BusyLabel(title: "Pair my ring", busyTitle: "Pairing…", isBusy: store.isBusy)
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("I already have a pairing key") { enteringKey = true }
                    .buttonStyle(GlassButtonStyle())
            }
            .disabled(store.isBusy)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .sheet(isPresented: $enteringKey) { KeyEntrySheet() }
    }

    private var statusEyebrow: String {
        switch store.activity {
        case .idle: "NO ACCOUNT · NO CLOUD"
        case .working: "PAIRING"
        case .failed: "COULDN'T PAIR"
        }
    }

    private var statusBody: String {
        switch store.activity {
        case .idle: "Put your factory-reset ring on its charger next to this iPhone. Its data stays on this iPhone."
        case .working(let stage): stage
        case .failed(let reason): reason
        }
    }

    private var statusColor: Color {
        if case .failed = store.activity { Theme.red } else { Theme.text2 }
    }
}

/// Shown once, right after a key is minted: the ring never gives the key back.
struct KeyBackupView: View {
    let keyHex: String
    @Environment(RingStore.self) private var store
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusDot()
                    Eyebrow("PAIRED · \(store.serial ?? "RING")")
                }
                Text("Save your pairing key").font(.largeTitle.weight(.semibold)).foregroundStyle(Theme.text1)
                Text("This key is the only way to talk to your ring. The ring can't show it again, so if you lose it you'll need a factory reset. It is saved to your iCloud Keychain; keep a copy in your password manager too.")
                    .font(.callout).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow("PAIRING KEY")
                Text(KeyFormat.grouped(keyHex))
                    .font(.mono(17, weight: .medium, relativeTo: .body))
                    .foregroundStyle(Theme.text1)
                    .textSelection(.enabled)
                    .accessibilityLabel("Pairing key")
            }
            .cardStyle()
            .padding(.top, 28)
            Spacer(minLength: 24)
            VStack(spacing: 12) {
                Button(copied ? "Copied" : "Copy key") {
                    UIPasteboard.general.string = keyHex
                    Haptics.tap()
                    copied = true
                }
                .buttonStyle(GlassButtonStyle())
                Button("I've saved it") { store.confirmKeyBackedUp() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!copied)
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
    }
}

struct KeyEntrySheet: View {
    @Environment(RingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var rejected = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Pairing key").font(.title2.weight(.semibold)).foregroundStyle(Theme.text1)
                Text("Paste the 32-character key your ring was paired with. It has to be this ring's key; any other is refused.")
                    .font(.callout).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                TextField("32 hex characters", text: $text, axis: .vertical)
                    .font(.mono(15, relativeTo: .body))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .cardStyle()
                    .accessibilityLabel("Pairing key")
                if rejected {
                    Text("That isn't a 32-character hex key.").font(.caption).foregroundStyle(Theme.red)
                }
            }
            Spacer(minLength: 0)
            Button("Use this key") {
                if store.adopt(key: text) {
                    dismiss()
                    Task { await store.sync() }
                } else {
                    rejected = true
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(text.isEmpty)
        }
        .padding(20)
        .padding(.top, 12)
        .presentationDetents([.medium])
        .presentationBackground(Theme.background)
        .onAppear { focused = true }
    }
}

enum KeyFormat {
    /// `a1b2 c3d4 …` — four characters a group, so the key can be checked by eye.
    static func grouped(_ keyHex: String) -> String {
        stride(from: 0, to: keyHex.count, by: 4).map { offset in
            let start = keyHex.index(keyHex.startIndex, offsetBy: offset)
            return String(keyHex[start..<(keyHex.index(start, offsetBy: 4, limitedBy: keyHex.endIndex) ?? keyHex.endIndex)])
        }
        .joined(separator: " ")
    }
}

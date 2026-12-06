import SwiftUI

/// The brand ring inside two discovery circles; an arc turns on the inner one while a ring is being looked for.
struct RingDiscoveryMark: View {
    var scanning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    var body: some View {
        ZStack {
            Circle().stroke(Theme.border1, lineWidth: 1).frame(width: 256, height: 256)
            Circle().stroke(Theme.border1, lineWidth: 1).frame(width: 176, height: 176)
            Image("BrandMark").resizable().scaledToFit().frame(width: 150, height: 150)
            if scanning {
                Circle().trim(from: 0, to: 0.18).stroke(Theme.text1, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .frame(width: 176, height: 176).rotationEffect(.degrees(rotating && !reduceMotion ? 360 : 0))
                    .onAppear { rotating = true }
                    .onDisappear { rotating = false }
                    .animation(reduceMotion ? nil : .linear(duration: 1.6).repeatForever(autoreverses: false), value: rotating)
            }
        }
        .frame(width: 256, height: 256)
        .accessibilityHidden(true)
    }
}

/// sleepywear's mark: the brand ring on a rounded tile.
/// While `syncing`, the band runs the sync animation; when `lastSync` changes it blooms once.
struct RingMark: View {
    var size: CGFloat = 48
    var syncing = false
    var progress: Double?
    var lastSync: SyncStats?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Bloom {
        var scale = 1.0
        var ripple = 1.0
        var glow = 0.0
    }

    var body: some View {
        let line = size * 0.057
        let band = size * 0.48 + line
        let tile = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ZStack {
            if syncing {
                SyncBand(lineWidth: line, progress: progress, radius: (band - line) / 2, pulses: true)
                    .transition(.opacity)
            } else {
                Image("BrandMark").resizable().scaledToFit()
                    .frame(width: size * 0.84, height: size * 0.84)
                    .transition(.opacity)
            }
        }
        .keyframeAnimator(initialValue: Bloom(), trigger: lastSync) { content, bloom in
            content.scaleEffect(reduceMotion ? 1 : bloom.scale)
                .background {
                    Circle().stroke(Theme.text1.opacity(reduceMotion ? 0 : bloom.glow), lineWidth: 1)
                        .frame(width: band, height: band)
                        .scaleEffect(bloom.ripple)
                }
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                CubicKeyframe(1.12, duration: 0.16)
                SpringKeyframe(1, duration: 0.6, spring: .bouncy)
            }
            KeyframeTrack(\.ripple) {
                LinearKeyframe(1, duration: 0.05)
                CubicKeyframe(1.8, duration: 0.7)
            }
            KeyframeTrack(\.glow) {
                LinearKeyframe(0.7, duration: 0.05)
                CubicKeyframe(0, duration: 0.7)
            }
        }
        .animation(.smooth(duration: 0.4), value: syncing)
        .frame(width: size, height: size)
        .background(Theme.card, in: tile)
        .clipShape(tile)
        .overlay(tile.stroke(Theme.border1, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

struct WelcomeView: View {
    @Environment(RingStore.self) private var store
    @State private var enteringKey = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            RingDiscoveryMark(scanning: store.isSearching)
            VStack(spacing: 12) {
                Text("sleepywear").font(.largeTitle.bold()).foregroundStyle(Theme.text1)
                    .accessibilityAddTraits(.isHeader)
                Eyebrow(statusEyebrow, color: store.isSearching ? Theme.text1 : statusColor)
                Text(statusBody)
                    .font(.body).foregroundStyle(statusColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 40)
            .padding(.horizontal, 40)
            Spacer(minLength: 24)
            VStack(spacing: 12) {
                if store.isSearching {
                    Button("Cancel") { store.cancelSearch() }
                        .buttonStyle(GlassButtonStyle())
                } else {
                    Button {
                        Task { await store.pair() }
                    } label: {
                        BusyLabel(title: "Pair my ring", busyTitle: "Pairing…", isBusy: store.isBusy)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("I already have a pairing key") { enteringKey = true }
                        .buttonStyle(GlassButtonStyle())
                    Button("Explore with sample data") { store.startDemo() }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text2)
                        .frame(minHeight: 44)
                        .accessibilityHint("Shows every screen filled with made-up data, without a ring")
                }
            }
            .disabled(store.isBusy && !store.isSearching)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .sensoryFeedback(.selection, trigger: store.isSearching)
        .sheet(isPresented: $enteringKey) { KeyEntrySheet() }
    }

    private var statusEyebrow: String {
        if store.isSearching { return "SEARCHING FOR RINGS NEARBY" }
        switch store.activity {
        case .idle: return "NO ACCOUNT · NO CLOUD OF OURS"
        case .working: return "PAIRING"
        case .failed: return "COULDN'T PAIR"
        }
    }

    private var statusBody: String {
        if store.isSearching { return "Put the ring on its charger and keep it next to this iPhone. This usually takes a few seconds." }
        switch store.activity {
        case .idle: return "Reads your ring directly over Bluetooth. Your data stays on this iPhone and in your own iCloud."
        case .working(let stage): return stage
        case .failed(let reason): return reason
        }
    }

    private var statusColor: Color {
        if case .failed = store.activity { Theme.danger } else { Theme.text2 }
    }
}

/// Shown once, right after a key is minted: the ring never gives the key back.
struct KeyBackupView: View {
    let keyHex: String
    @Environment(RingStore.self) private var store
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        StatusLabel(text: "RING PAIRED")
                        Text("Save your pairing key").font(.largeTitle.bold()).foregroundStyle(Theme.text1)
                            .accessibilityAddTraits(.isHeader)
                        Text("This key is what lets sleepywear talk to your ring. It is shown once. Without it, the ring has to be factory-reset before it can pair again.")
                            .font(.body).foregroundStyle(Theme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Eyebrow("PAIRING KEY · \(keyHex.count) CHARACTERS")
                        KeyGroupsGrid(keyHex: keyHex).padding(.top, 14)
                        Button {
                            UIPasteboard.general.string = keyHex
                            Haptics.tap()
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy key", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(GlassButtonStyle(height: 48))
                        .padding(.top, 18)
                    }
                    .dataCard()
                    HStack(spacing: 12) {
                        Image(systemName: "icloud").font(.system(size: 20)).foregroundStyle(Theme.text1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Saved to your iCloud Keychain").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                            Text("Your other Apple devices can pair without typing it.").font(.footnote).foregroundStyle(Theme.text2)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    .cardSurface(radius: 18)
                    .accessibilityElement(children: .combine)
                }
                .padding(.top, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 14) {
                Button("Continue") { store.confirmKeyBackedUp() }
                    .buttonStyle(PrimaryButtonStyle())
                Eyebrow("YOU CAN SEE IT AGAIN IN SETTINGS")
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 16)
    }
}

/// The key in groups of four, four groups a row, so it can be read back and checked by eye.
struct KeyGroupsGrid: View {
    let keyHex: String
    var masked = false

    var body: some View {
        let groups = KeyFormat.groups(keyHex)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 10) {
            ForEach(groups.indices, id: \.self) { index in
                Text(masked && index < groups.count - 1 ? "••••" : groups[index].uppercased())
                    .font(.mono(22, relativeTo: .title3)).tracking(0.9).foregroundStyle(Theme.text1)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pairing key, \(groups.count) groups of 4 characters")
        .accessibilityValue(masked ? "Hidden" : groups.map { $0.uppercased().map(String.init).joined(separator: " ") }.joined(separator: ", "))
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
                    Text("That isn't a 32-character hex key.").font(.caption).foregroundStyle(Theme.danger)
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
    static func groups(_ keyHex: String) -> [String] {
        grouped(keyHex).split(separator: " ").map(String.init)
    }

    /// `a1b2 c3d4 …` — four characters a group, so the key can be checked by eye.
    static func grouped(_ keyHex: String) -> String {
        stride(from: 0, to: keyHex.count, by: 4).map { offset in
            let start = keyHex.index(keyHex.startIndex, offsetBy: offset)
            return String(keyHex[start..<(keyHex.index(start, offsetBy: 4, limitedBy: keyHex.endIndex) ?? keyHex.endIndex)])
        }
        .joined(separator: " ")
    }
}

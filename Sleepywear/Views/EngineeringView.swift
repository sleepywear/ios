import CryptoKit
import SwiftUI

/// The ring's firmware and protocol versions, with the way into the engineering view.
struct RingDetailsCard: View {
    @Environment(RingStore.self) private var store
    @State private var details: RingDetails?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("RING DETAILS").accessibilityAddTraits(.isHeader)
            RowStack {
                ValueRow("Firmware", value: details?.firmware ?? "—")
                ValueRow("Bootloader", value: details?.bootloader ?? "—")
                ValueRow("Protocol API", value: details?.apiVersion ?? "—")
                ValueRow("Serial", value: details?.serial ?? store.serial ?? "—")
                if let hardware = details?.hardware, !hardware.isEmpty {
                    ValueRow("Hardware", value: hardware)
                }
                NavigationLink {
                    EngineeringView()
                } label: {
                    HStack {
                        Text("Engineering").font(.body).foregroundStyle(Theme.text1)
                        Spacer(minLength: 8)
                        Eyebrow("STREAMS · CLOCK · STORE")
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
        .task(id: store.snapshot?.lastSync) { await load() }
    }

    private func load() async {
        if store.isDemo {
            details = RingDetails(serial: store.snapshot?.serial, hardware: store.snapshot?.hardware, firmware: store.snapshot?.firmware)
            return
        }
        let path = RingStore.dbPath
        details = await Task.detached { RingDetails.load(dbPath: path) }.value
    }
}

/// Under the hood: the ring's identity and clock, the sync cursor, every event stream with its size,
/// decode rate and cadence, the ring's own log, and the SQLite file. Dense on purpose, and copyable
/// as plain text for bug reports.
struct EngineeringView: View {
    /// One labelled value; sections of these render as rows and as the copied report.
    struct Field: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    @Environment(RingStore.self) private var store
    @State private var report: EngineeringReport?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if store.isDemo {
                    EmptyStateCard(title: "No engineering data in sample data",
                                   message: "Sample data is made up on the spot, so there's no ring, clock or database underneath it. Pair a ring to see them.")
                } else if !loaded {
                    LoadingBlock(height: 220)
                    LoadingBlock(height: 160)
                    LoadingBlock(height: 320)
                } else if let report {
                    fieldCard("RING", ringFields(report))
                    fieldCard("LINK & SYNC", linkFields(report))
                    fieldCard("DECODER", decoderFields(report))
                    streamsCard(report)
                    logCard(report)
                    fieldCard("STORE", storeFields(report))
                } else {
                    EmptyStateCard(title: "Nothing synced yet",
                                   message: "The database is made on the first sync. Sync once and the ring's details show up here.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Engineering")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Copy report", systemImage: "doc.on.doc") {
                    guard let report else { return }
                    UIPasteboard.general.string = text(report)
                    Haptics.success()
                }
                .disabled(report == nil || store.isDemo)
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    // MARK: Sections

    private func ringFields(_ report: EngineeringReport) -> [Field] {
        let ring = report.ring
        return [
            Field(label: "Serial", value: ring.serial ?? store.serial ?? "—"),
            Field(label: "Hardware id", value: ring.hardware.flatMap { $0.isEmpty ? nil : $0 } ?? "not reported"),
            Field(label: "Firmware", value: ring.firmware ?? "—"),
            Field(label: "Bootloader", value: ring.bootloader ?? "—"),
            Field(label: "Protocol API", value: ring.apiVersion ?? "—"),
            Field(label: "MAC", value: ring.mac?.uppercased() ?? "—"),
            Field(label: "Peripheral", value: RingLink.knownRing?.uuidString ?? "—"),
            Field(label: "Last boot", value: Self.timestamp(report.lastBoot)),
            Field(label: "Boot reason", value: report.bootReason.map { String(format: "0x%04X", $0) } ?? "—"),
            Field(label: "Uptime at sync", value: report.uptimeAtLastSync.map(Self.uptime) ?? "—"),
            Field(label: "Device row", value: Self.timestamp(ring.updated)),
            Field(label: "Paired", value: Self.timestamp(store.pairedAt)),
            Field(label: "Key SHA-256", value: keyFingerprint ?? "no key"),
        ]
    }

    private func linkFields(_ report: EngineeringReport) -> [Field] {
        var fields = [
            Field(label: "Next cursor", value: report.nextCursor.map { "\($0)" } ?? "—"),
            Field(label: "Last sync", value: Self.timestamp(report.lastSync)),
        ]
        if let stats = store.lastSyncStats {
            fields += [
                Field(label: "Sync duration", value: String(format: "%.1f s", stats.seconds)),
                Field(label: "Sync events", value: stats.events.formatted()),
                Field(label: "Throughput", value: stats.seconds > 0 ? String(format: "%.1f ev/s", Double(stats.events) / stats.seconds) : "—"),
            ]
        }
        fields += [
            Field(label: "time_sync", value: report.count(of: "time_sync").formatted()),
            Field(label: "Last sync source", value: report.lastTimeSyncSource ?? (report.count(of: "time_sync") > 0 ? "none given" : "—")),
            Field(label: "ble_connection", value: report.count(of: "ble_connection").formatted()),
            Field(label: "scan_start", value: report.count(of: "scan_start").formatted()),
        ]
        return fields
    }

    private func decoderFields(_ report: EngineeringReport) -> [Field] {
        let share = report.totalEvents > 0 ? Double(report.decodedEvents) / Double(report.totalEvents) : 0
        let undecoded = report.streams.filter { $0.decoded < $0.count }
        return [
            Field(label: "decoder_version", value: report.decoderVersion ?? "—"),
            Field(label: "Decoded", value: "\(Self.percent(share)) · \(report.decodedEvents.formatted())/\(report.totalEvents.formatted())"),
            Field(label: "Undecoded types", value: undecoded.isEmpty ? "none" : "\(undecoded.count)"),
        ] + undecoded.map { stream in
            Field(label: Self.hex(stream.tag),
                  value: stream.decoded > 0 ? "\(stream.name) (\(Self.percent(stream.decodedShare)))" : stream.name)
        }
    }

    private func storeFields(_ report: EngineeringReport) -> [Field] {
        let info = Bundle.main.infoDictionary
        return [
            Field(label: "File", value: ByteCountFormatter.string(fromByteCount: report.fileBytes, countStyle: .file) + " incl. -wal/-shm"),
            Field(label: "Pages", value: "\(report.pageCount.formatted()) × \(report.pageSize.formatted()) B"),
            Field(label: "Free pages", value: report.freePages.formatted()),
            Field(label: "Journal", value: report.journalMode ?? "—"),
            Field(label: "SQLite", value: report.sqliteVersion ?? "—"),
        ] + report.tables.map { Field(label: $0.name, value: "\($0.rows.formatted()) rows") } + [
            Field(label: "App", value: "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"),
            Field(label: "iOS", value: ProcessInfo.processInfo.operatingSystemVersionString),
            Field(label: "Model", value: Self.modelIdentifier),
        ]
    }

    // MARK: Cards

    private func fieldCard(_ title: String, _ fields: [Field]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(title).accessibilityAddTraits(.isHeader)
            RowStack {
                ForEach(fields) { field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(field.label).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                            .fixedSize()
                        Spacer(minLength: 8)
                        Text(field.value).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 9)
                    .frame(minHeight: 36)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 6)
        }
        .dataCard()
    }

    private func streamsCard(_ report: EngineeringReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("EVENT STREAMS").accessibilityAddTraits(.isHeader)
                Spacer()
                Eyebrow("\(report.streams.count) TYPES")
            }
            if report.streams.isEmpty {
                Text("Nothing synced yet.").font(.subheadline).foregroundStyle(Theme.text2).padding(.top, 10)
            } else {
                RowStack {
                    ForEach(report.streams) { stream in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(Self.hex(stream.tag)).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                                Text(stream.name).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 8)
                                Text(stream.count.formatted()).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                            }
                            Text(Self.streamDetail(stream))
                                .font(.mono(11, relativeTo: .caption2))
                                .foregroundStyle(stream.decoded == 0 ? Theme.amber : Theme.text2)
                        }
                        .padding(.vertical, 8)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 6)
                ChartNote("Bytes are payloads as stored. Rate is events per hour over the ring-clock span of each type, which restarts at every boot.")
                    .padding(.top, 10)
            }
        }
        .dataCard()
    }

    private func logCard(_ report: EngineeringReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("RING LOG").accessibilityAddTraits(.isHeader)
                Spacer()
                Eyebrow("NEWEST \(report.log.count) · NEWEST FIRST")
            }
            if report.log.isEmpty {
                Text("No log events yet.").font(.subheadline).foregroundStyle(Theme.text2).padding(.top, 10)
            } else {
                RowStack {
                    ForEach(report.log) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Self.logTime(line)).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.name).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text1)
                                Text(line.text).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 6)
                ChartNote("Wall times come from the nearest time sync on the ring's clock; the ring keeps time in tenths of a second since boot.")
                    .padding(.top, 10)
            }
        }
        .dataCard()
    }

    // MARK: Report

    /// The whole view as plain text, aligned for a monospaced paste.
    private func text(_ report: EngineeringReport) -> String {
        func block(_ title: String, _ fields: [Field]) -> String {
            let width = (fields.map(\.label.count).max() ?? 0) + 2
            return "== \(title) ==\n" + fields.map { $0.label.padding(toLength: width, withPad: " ", startingAt: 0) + $0.value }
                .joined(separator: "\n")
        }
        let nameWidth = (report.streams.map(\.name.count).max() ?? 4) + 2
        let streams = ["TAG   " + "NAME".padding(toLength: nameWidth, withPad: " ", startingAt: 0) + "COUNT      BYTES  DECODED  PER HOUR"]
            + report.streams.map { stream in
                Self.hex(stream.tag).padding(toLength: 6, withPad: " ", startingAt: 0)
                    + stream.name.padding(toLength: nameWidth, withPad: " ", startingAt: 0)
                    + Self.leftPad("\(stream.count)", 5) + Self.leftPad(Self.bytes(stream.bytes), 11)
                    + Self.leftPad(Self.percent(stream.decodedShare), 9)
                    + Self.leftPad(stream.perHour.map { String(format: "%.1f", $0) } ?? "—", 10)
            }
        let log = report.log.map { "\(Self.logTime($0))  ring \($0.ringTimestamp)  \($0.name)  \($0.text)" }
        return [
            "sleepywear engineering report · \(Self.timestamp(.now))",
            block("RING", ringFields(report)),
            block("LINK & SYNC", linkFields(report)),
            block("DECODER", decoderFields(report)),
            "== EVENT STREAMS ==\n" + streams.joined(separator: "\n"),
            "== RING LOG (newest first) ==\n" + log.joined(separator: "\n"),
            block("STORE", storeFields(report)),
        ].joined(separator: "\n\n") + "\n"
    }

    private func load() async {
        guard !store.isDemo else { return }
        let path = RingStore.dbPath
        report = await Task.detached { EngineeringReport.load(dbPath: path) }.value
        loaded = true
    }

    /// First 8 hex digits of the key's SHA-256: enough to tell keys apart, nothing that opens the ring.
    private var keyFingerprint: String? {
        guard let hex = store.keyHex else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex), index < hex.endIndex {
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return SHA256.hash(data: bytes).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Formatting

    private static func hex(_ tag: Int) -> String { String(format: "0x%02x", tag) }

    private static func percent(_ share: Double) -> String {
        share >= 1 || share == 0 ? String(format: "%.0f%%", share * 100) : String(format: "%.1f%%", share * 100)
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private static func streamDetail(_ stream: EngineeringReport.Stream) -> String {
        let rate = stream.perHour.map { String(format: "%.1f/h", $0) } ?? "—/h"
        return "\(bytes(stream.bytes)) · \(percent(stream.decodedShare)) decoded · \(rate)"
    }

    private static func leftPad(_ text: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - text.count)) + text
    }

    /// "2d 03h 12m", "16h 01m 19s".
    private static func uptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let (days, hours, minutes) = (total / 86_400, total % 86_400 / 3600, total % 3600 / 60)
        return days > 0 ? String(format: "%dd %02dh %02dm", days, hours, minutes)
                        : String(format: "%dh %02dm %02ds", hours, minutes, total % 60)
    }

    private static func timestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    private static func logTime(_ line: EngineeringReport.LogLine) -> String {
        guard let date = line.date else { return "ring \(line.ringTimestamp)" }
        return date.formatted(Date.VerbatimFormatStyle(
            format: "\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    /// The hardware model (`iPhone17,1`), or the simulated one on the simulator.
    private static let modelIdentifier: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return "\(simulated) (simulator)" }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()
}

import OuraCore
import SwiftUI

/// Every event the ring has sent, as stored: types and counts, then each event's decoded
/// fields. Plus the whole database, or the research CSVs, to take elsewhere.
struct RawDataView: View {
    struct EventType: Identifiable {
        let name: String
        let total: Int
        let decoded: Int
        var id: String { name }
    }

    @Environment(RingStore.self) private var store
    @State private var types: [EventType]?
    @State private var query = ""
    @State private var exportURL: URL?
    @State private var exporting: String?
    @State private var exportError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if store.isDemo {
                    EmptyStateCard(title: "No raw events in sample data",
                                   message: "Sample data is made up on the spot, so there's nothing underneath it. Pair a ring to browse what it sends.")
                } else {
                    exportCard
                    typesCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Raw data")
        .searchable(text: $query, prompt: "Event type")
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $exportURL) { url in
            ShareLink(item: url) { Label("Share \(url.lastPathComponent)", systemImage: "square.and.arrow.up") }
                .buttonStyle(GlassButtonStyle())
                .padding(20)
                .presentationDetents([.height(120)])
                .presentationBackground(Theme.background)
        }
    }

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("EXPORT").accessibilityAddTraits(.isHeader)
            Text("The database is SQLite: every event with its raw bytes and decoded JSON. The research CSVs hold per-beat intervals, motion, SpO2 ratios and temperature for the last 7 days.")
                .font(.footnote).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            HStack(spacing: 10) {
                Button { Task { await export(.database) } } label: {
                    BusyLabel(title: "Database", busyTitle: "Exporting…", isBusy: exporting == "database")
                }
                Button { Task { await export(.csv) } } label: {
                    BusyLabel(title: "CSVs", busyTitle: "Exporting…", isBusy: exporting == "csv")
                }
            }
            .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
            .disabled(exporting != nil)
            .padding(.top, 12)
            if let exportError {
                Text(exportError).font(.footnote).foregroundStyle(Theme.danger).padding(.top, 8)
            }
        }
        .dataCard()
    }

    private var typesCard: some View {
        let shown = (types ?? []).filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("EVENT TYPES").accessibilityAddTraits(.isHeader)
                Spacer()
                if let types { Eyebrow("\(types.reduce(0) { $0 + $1.total }.formatted()) EVENTS") }
            }
            if types == nil {
                LoadingBlock(height: 160).padding(.top, 10)
            } else if shown.isEmpty {
                Text(query.isEmpty ? "Nothing synced yet." : "No event type matches “\(query)”.")
                    .font(.subheadline).foregroundStyle(Theme.text2).padding(.top, 10)
            } else {
                RowStack {
                    ForEach(shown) { type in
                        NavigationLink {
                            RawEventsView(name: type.name)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(type.name).font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
                                    Text(type.decoded == type.total ? "all decoded" : "\(type.decoded.formatted()) decoded")
                                        .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                                }
                                Spacer(minLength: 8)
                                Text(type.total.formatted()).font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text2)
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text3)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 6)
            }
        }
        .dataCard()
    }

    private func load() async {
        let path = RingStore.dbPath
        let json = await Task.detached { eventsJson(dbPath: path, nameFilter: "", limit: 0) }.value
        let counts = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["counts"] as? [[String: Any]] ?? []
        types = counts.compactMap { row in
            guard let name = row["name"] as? String else { return nil }
            return EventType(name: name, total: (row["total"] as? NSNumber)?.intValue ?? 0, decoded: (row["decoded"] as? NSNumber)?.intValue ?? 0)
        }
    }

    private enum Export { case database, csv }

    private func export(_ kind: Export) async {
        exporting = kind == .database ? "database" : "csv"
        exportError = nil
        defer { exporting = nil }
        let path = RingStore.dbPath
        let directory = FileManager.default.temporaryDirectory.appending(path: "export-\(UUID().uuidString)")
        let offset = Double(TimeZone.current.secondsFromGMT()) / 3600
        let result = await Task.detached { () -> Result<URL, Error> in
            Result {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                switch kind {
                case .database:
                    let url = directory.appending(path: "sleepywear-\(Date.now.formatted(.iso8601.year().month().day())).sqlite")
                    try exportDatabase(dbPath: path, outPath: url.path)
                    return url
                case .csv:
                    let now = Date.now.timeIntervalSince1970
                    return URL(fileURLWithPath: try researchExport(
                        dbPath: path, startUnix: now - 7 * 86400, endUnix: now,
                        streams: ["rr_intervals", "rr_quality", "sleep_movement_30s", "motion_30s", "spo2_raw", "skin_temperature"],
                        tzOffsetHours: offset, outDir: directory.path))
                }
            }
        }.value
        switch result {
        case .success(let url): exportURL = url
        case .failure(let error): exportError = "Couldn't export: \(error.localizedDescription)"
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// The newest events of one type, each with its time, tag, size and decoded fields.
struct RawEventsView: View {
    struct Event: Identifiable {
        let id: Int
        let date: Date?
        let ringTimestamp: Int
        let tag: Int
        let bytes: Int
        let json: String?
    }

    let name: String
    @State private var events: [Event]?
    @State private var limit: UInt32 = 200

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let events {
                    Eyebrow("NEWEST \(events.count.formatted()) · NEWEST FIRST").padding(.leading, 4)
                    ForEach(events) { event in
                        row(event)
                    }
                    if events.count == Int(limit) {
                        Button("Load \(limit.formatted()) more") {
                            limit *= 2
                            Task { await load() }
                        }
                        .buttonStyle(GlassButtonStyle(height: 44, font: .subheadline.weight(.medium)))
                    }
                } else {
                    LoadingBlock(height: 120)
                    LoadingBlock(height: 120)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func row(_ event: Event) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(event.date.map { $0.formatted(.dateTime.month(.abbreviated).day().hour().minute().second()) } ?? "time unknown")
                    .font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                Spacer()
                Eyebrow(String(format: "TAG 0x%02X · %d B · RING %d", event.tag, event.bytes, event.ringTimestamp))
            }
            Text(event.json ?? "Not decoded: only the raw bytes are stored.")
                .font(.mono(11, relativeTo: .caption2)).foregroundStyle(event.json == nil ? Theme.text3 : Theme.text2)
                .lineLimit(12)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 18)
        .contextMenu {
            if let json = event.json {
                Button("Copy JSON", systemImage: "doc.on.doc") { UIPasteboard.general.string = json }
            }
        }
    }

    private func load() async {
        let path = RingStore.dbPath, name = name, limit = limit
        let json = await Task.detached { eventsJson(dbPath: path, nameFilter: name, limit: limit) }.value
        let rows = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["events"] as? [[String: Any]] ?? []
        events = rows.enumerated().map { index, row in
            let decoded = row["decoded"].flatMap { $0 is NSNull ? nil : $0 }
            let pretty = decoded.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) }
            return Event(id: index,
                         date: (row["unix_s"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
                         ringTimestamp: (row["ring_timestamp"] as? NSNumber)?.intValue ?? 0,
                         tag: (row["tag"] as? NSNumber)?.intValue ?? 0,
                         bytes: (row["body_len"] as? NSNumber)?.intValue ?? 0,
                         json: pretty.map { String(decoding: $0, as: UTF8.self) })
        }
    }
}

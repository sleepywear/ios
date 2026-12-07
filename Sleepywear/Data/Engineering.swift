import Foundation
import SQLite3

/// The ring's identity as it last reported it: the device row, plus the bootloader from its newest `ring_start`.
struct RingDetails: Sendable {
    var serial: String?
    var hardware: String?
    var firmware: String?
    var bootloader: String?
    var apiVersion: String?
    var mac: String?
    var updated: Date?

    nonisolated static func load(dbPath: String) -> RingDetails? {
        guard let db = ReadOnlyDatabase(path: dbPath) else { return nil }
        return load(db)
    }

    fileprivate static func load(_ db: ReadOnlyDatabase) -> RingDetails {
        var details = RingDetails()
        db.each("SELECT serial, hardware_id, firmware, api_version, mac, updated_unix FROM device ORDER BY updated_unix DESC LIMIT 1") { row in
            details.serial = row.text(0)
            details.hardware = row.text(1)
            details.firmware = row.text(2)
            details.apiVersion = row.text(3)
            details.mac = row.text(4)
            details.updated = row.int(5).map { Date(timeIntervalSince1970: Double($0)) }
        }
        db.each("SELECT decoded_json FROM events WHERE tag = \(EventTag.ringStart) AND decoded_json IS NOT NULL ORDER BY id DESC LIMIT 1") { row in
            let start = jsonObject(row.text(0))
            details.bootloader = start["bootloader_version"] as? String
            details.firmware = details.firmware ?? start["firmware_version"] as? String
            details.apiVersion = details.apiVersion ?? start["api_version"] as? String
        }
        return details
    }
}

/// Everything under the hood, for the engineering view and bug reports: the ring's identity and clock,
/// the sync cursor, how much of each event stream decodes, the ring's own log and the SQLite file.
/// Read straight from the database, read-only, so it shows what is stored rather than what the app made of it.
struct EngineeringReport: Sendable {
    /// One event type: how many, how big, how much decodes, and how often the ring sends it.
    struct Stream: Sendable, Identifiable {
        let tag: Int
        let name: String
        let count: Int
        let bytes: Int64
        let decoded: Int
        /// Ring-clock span between the first and last event, in deciseconds.
        let span: Int
        var id: String { "\(tag)-\(name)" }

        var decodedShare: Double { count > 0 ? Double(decoded) / Double(count) : 0 }
        var perHour: Double? { span > 0 && count > 1 ? Double(count) / (Double(span) / 36_000) : nil }
    }

    /// One line of the ring's own log, placed on the wall clock through the nearest time sync.
    struct LogLine: Sendable, Identifiable {
        let id: Int
        let date: Date?
        let ringTimestamp: Int
        let name: String
        let text: String
    }

    struct TableCount: Sendable, Identifiable {
        let name: String
        let rows: Int
        var id: String { name }
    }

    var ring = RingDetails()
    var lastBoot: Date?
    var bootReason: Int?
    /// Seconds on the ring's clock at the last time sync, which counts from boot.
    var uptimeAtLastSync: TimeInterval?
    var nextCursor: Int?
    var lastSync: Date?
    var lastTimeSyncSource: String?
    var decoderVersion: String?
    var streams: [Stream] = []
    var log: [LogLine] = []
    var tables: [TableCount] = []
    var fileBytes: Int64 = 0
    var pageSize = 0
    var pageCount = 0
    var freePages = 0
    var journalMode: String?
    var sqliteVersion: String?

    var totalEvents: Int { streams.reduce(0) { $0 + $1.count } }
    var decodedEvents: Int { streams.reduce(0) { $0 + $1.decoded } }
    func count(of name: String) -> Int { streams.first { $0.name == name }?.count ?? 0 }

    nonisolated static func load(dbPath: String) -> EngineeringReport? {
        guard let db = ReadOnlyDatabase(path: dbPath) else { return nil }
        var report = EngineeringReport()
        report.ring = RingDetails.load(db)
        report.fileBytes = ["", "-wal", "-shm"].reduce(0) { total, suffix in
            total + ((try? FileManager.default.attributesOfItem(atPath: dbPath + suffix)[.size] as? Int64) ?? 0)
        }

        db.each("SELECT next_cursor, last_sync_unix FROM sync_state ORDER BY last_sync_unix DESC LIMIT 1") { row in
            report.nextCursor = row.int(0)
            report.lastSync = row.int(1).map { Date(timeIntervalSince1970: Double($0)) }
        }
        db.each("SELECT value FROM store_meta WHERE key = 'decoder_version'") { report.decoderVersion = $0.text(0) }

        db.each("""
            SELECT tag, name, COUNT(*), SUM(LENGTH(body)), COUNT(decoded_json), MAX(ring_timestamp) - MIN(ring_timestamp)
            FROM events GROUP BY tag, name ORDER BY COUNT(*) DESC
            """) { row in
            report.streams.append(Stream(tag: row.int(0) ?? 0, name: row.text(1) ?? "?", count: row.int(2) ?? 0,
                                         bytes: Int64(row.int(3) ?? 0), decoded: row.int(4) ?? 0, span: row.int(5) ?? 0))
        }

        var clock = RingClock()
        db.each("SELECT id FROM events WHERE tag = \(EventTag.ringStart) ORDER BY id") { row in
            if let id = row.int(0) { clock.boots.append(id) }
        }
        var syncs: [(id: Int, ring: Int, unix: Double, source: String?)] = []
        db.each("SELECT id, ring_timestamp, decoded_json FROM events WHERE tag = \(EventTag.timeSync) AND decoded_json IS NOT NULL ORDER BY id") { row in
            let fields = jsonObject(row.text(2))
            guard let id = row.int(0), let ring = row.int(1), let unix = (fields["unix_time"] as? NSNumber)?.doubleValue else { return }
            syncs.append((id, ring, unix, fields["source"] as? String))
        }
        // The phone's own time is the one to trust; syncs without a source carry the ring's clock from before.
        let fromPhone = syncs.filter { $0.source == "phone" }
        clock.anchors = (fromPhone.isEmpty ? syncs : fromPhone).map { RingClock.Anchor(id: $0.id, ring: $0.ring, unix: $0.unix) }
        if let last = syncs.last {
            report.uptimeAtLastSync = Double(last.ring) / 10
            report.lastTimeSyncSource = last.source
        }

        db.each("SELECT id, ring_timestamp, decoded_json FROM events WHERE tag = \(EventTag.ringStart) ORDER BY id DESC LIMIT 1") { row in
            guard let id = row.int(0), let ring = row.int(1) else { return }
            report.lastBoot = clock.date(id: id, ring: ring)
            report.bootReason = (jsonObject(row.text(2))["reason"] as? NSNumber)?.intValue
        }

        let logged = [EventTag.ringStart, EventTag.timeSync, EventTag.stateChange, EventTag.wearEvent, EventTag.featureSession]
        db.each("""
            SELECT id, ring_timestamp, name, decoded_json FROM events
            WHERE tag IN (\(logged.map(String.init).joined(separator: ","))) ORDER BY id DESC LIMIT 30
            """) { row in
            guard let id = row.int(0), let ring = row.int(1) else { return }
            let name = row.text(2) ?? "?"
            report.log.append(LogLine(id: id, date: clock.date(id: id, ring: ring), ringTimestamp: ring, name: name,
                                      text: summary(name: name, json: row.text(3))))
        }

        var tableNames: [String] = []
        db.each("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name") { row in
            if let name = row.text(0) { tableNames.append(name) }
        }
        for name in tableNames {
            db.each("SELECT COUNT(*) FROM \"\(name.replacingOccurrences(of: "\"", with: "\"\""))\"") { row in
                report.tables.append(TableCount(name: name, rows: row.int(0) ?? 0))
            }
        }
        db.each("PRAGMA page_size") { report.pageSize = $0.int(0) ?? 0 }
        db.each("PRAGMA page_count") { report.pageCount = $0.int(0) ?? 0 }
        db.each("PRAGMA freelist_count") { report.freePages = $0.int(0) ?? 0 }
        db.each("PRAGMA journal_mode") { report.journalMode = $0.text(0) }
        db.each("SELECT sqlite_version()") { report.sqliteVersion = $0.text(0) }
        return report
    }

    /// A few words from an event's decoded fields, for one line of the log.
    private static func summary(name: String, json: String?) -> String {
        guard json != nil else { return "not decoded" }
        let fields = jsonObject(json)
        func value(_ key: String) -> String? {
            switch fields[key] {
            case let string as String: string
            case let number as NSNumber: number.stringValue
            default: nil
            }
        }
        let parts: [String?] = switch name {
        case "ring_start":
            ["boot", value("firmware_version").map { "fw \($0)" },
             (fields["reason"] as? NSNumber).map { String(format: "reason 0x%04X", $0.intValue) }]
        case "time_sync": [value("source") ?? "no source", value("unix_time").map { "unix \($0)" }]
        case "state_change": [value("text"), value("state").map { "state \($0)" }]
        case "wear_event": [value("state").map { "state \($0)" }, value("text")]
        case "feature_session":
            [value("feature_id").map { "feature \($0)" }, value("session_status").map { "status \($0)" },
             value("value").map { "value \($0)" }]
        default: fields.keys.sorted().map { key in value(key).map { "\(key) \($0)" } }
        }
        return parts.compactMap { $0 }.joined(separator: " · ").ifEmpty("—")
    }
}

/// Ring event tags this file looks up directly (the ring protocol's numbering).
private enum EventTag {
    static let ringStart = 0x41
    static let timeSync = 0x42
    static let stateChange = 0x45
    static let wearEvent = 0x53
    static let featureSession = 0x6C
}

/// Maps ring-clock deciseconds to wall time through the nearest time sync of the same boot.
/// The ring's clock restarts at every boot, so a sync from another boot says nothing about it.
private struct RingClock {
    struct Anchor {
        let id: Int
        let ring: Int
        let unix: Double
    }

    /// Event ids of each `ring_start`, in order.
    var boots: [Int] = []
    var anchors: [Anchor] = []

    private func boot(of id: Int) -> Int { boots.lastIndex { $0 <= id } ?? 0 }

    func date(id: Int, ring: Int) -> Date? {
        let boot = boot(of: id)
        guard let anchor = anchors.filter({ self.boot(of: $0.id) == boot }).min(by: { abs($0.ring - ring) < abs($1.ring - ring) })
        else { return nil }
        return Date(timeIntervalSince1970: anchor.unix - Double(anchor.ring - ring) / 10)
    }
}

private func jsonObject(_ text: String?) -> [String: Any] {
    guard let text else { return [:] }
    return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
}

/// A read-only SQLite connection that closes itself, for a handful of queries.
private final class ReadOnlyDatabase {
    struct Row {
        let statement: OpaquePointer

        func text(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }

        func int(_ column: Int32) -> Int? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(statement, column))
        }
    }

    private var db: OpaquePointer?

    init?(path: String) {
        guard FileManager.default.fileExists(atPath: path),
              sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        sqlite3_busy_timeout(db, 2000)
    }

    deinit { sqlite3_close(db) }

    /// Runs `sql` and hands each row to `body`; a query that fails yields no rows.
    func each(_ sql: String, _ body: (Row) -> Void) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            body(Row(statement: statement))
        }
    }
}

import CloudKit
import Foundation
import OuraCore

/// A copy of the ring database in the person's private iCloud database, so a new or second
/// iPhone starts with their history. One record per ring, replaced after every sync.
///
/// The pairing key is not here: it lives in iCloud Keychain (see `RingKeychain`).
enum CloudBackup {
    static let containerID = "iCloud.com.jonathanng.sleepywear"
    private static let recordType = "RingBackup"

    private static var container: CKContainer { CKContainer(identifier: containerID) }
    private static func recordID(_ serial: String) -> CKRecord.ID { CKRecord.ID(recordName: "ring-\(serial)") }

    /// False when the person is signed out of iCloud or has iCloud Drive off for this app.
    nonisolated static func isAvailable() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    /// Uploads a consistent snapshot of the database, replacing the previous backup.
    nonisolated static func upload(dbPath: String, serial: String) async throws {
        let copy = FileManager.default.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: copy) }
        // A vacuumed copy, not the live file: the store runs in WAL mode.
        _ = try backupDatabase(dbPath: dbPath, destPath: copy.path)
        let record = CKRecord(recordType: recordType, recordID: recordID(serial))
        record["serial"] = serial
        record["database"] = CKAsset(fileURL: copy)
        let (saved, _) = try await container.privateCloudDatabase
            .modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        _ = try saved[record.recordID]?.get()
    }

    /// Copies the backup into place. Returns when it was made, or nil when there is none.
    nonisolated static func restore(serial: String, to dbPath: String) async throws -> Date? {
        do {
            let record = try await container.privateCloudDatabase.record(for: recordID(serial))
            guard let source = (record["database"] as? CKAsset)?.fileURL else { return nil }
            try FileManager.default.copyItem(atPath: source.path, toPath: dbPath)
            return record.modificationDate
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    nonisolated static func delete(serial: String) async {
        _ = try? await container.privateCloudDatabase.deleteRecord(withID: recordID(serial))
    }
}

/// A folder of plain files another app can read, rewritten after every sync: the whole database, plus
/// CSVs of the nights, their five-minute readings and each day's activity. One file per kind covering
/// all the history, each replaced in place, so a path copied once keeps working.
///
/// It lives in iCloud Drive (Files › iCloud Drive › sleepywear, and on a Mac under
/// ~/Library/Mobile Documents/iCloud~com~jonathanng~sleepywear/Documents), or On My iPhone when
/// iCloud Drive is off.
enum ExportFolder {
    /// The folder, creating it if needed. Looks up iCloud Drive, so call it off the main actor.
    nonisolated static func location() throws -> URL {
        let folder = FileManager.default.url(forUbiquityContainerIdentifier: CloudBackup.containerID)?.appending(path: "Documents")
            ?? URL.documentsDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    nonisolated static func isInICloud(_ folder: URL) -> Bool {
        folder.path.contains("Mobile Documents")
    }

    nonisolated static func write(dbPath: String, data: RingData) throws -> URL {
        let folder = try location()
        // Coordinated, so iCloud Drive never uploads a file half-written.
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &coordinationError) { folder in
            do { try writeFiles(into: folder, dbPath: dbPath, data: data) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
        return folder
    }

    private static func writeFiles(into folder: URL, dbPath: String, data: RingData) throws {
        let staged = FileManager.default.temporaryDirectory.appending(path: "export-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: staged) }
        try exportDatabase(dbPath: dbPath, outPath: staged.path)
        let database = folder.appending(path: "sleepywear.sqlite")
        if FileManager.default.fileExists(atPath: database.path) {
            _ = try FileManager.default.replaceItemAt(database, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: database)
        }
        try nights(data).write(to: folder.appending(path: "nights.csv"), atomically: true, encoding: .utf8)
        try nightVitals(data).write(to: folder.appending(path: "night_vitals.csv"), atomically: true, encoding: .utf8)
        try activity(data).write(to: folder.appending(path: "daily_activity.csv"), atomically: true, encoding: .utf8)
        try readme.write(to: folder.appending(path: "README.txt"), atomically: true, encoding: .utf8)
    }

    private static let time = Date.ISO8601FormatStyle(timeZone: .current)

    private static func cell(_ value: Double?, decimals: Int = 0) -> String {
        value.map { String(format: "%.\(decimals)f", $0) } ?? ""
    }

    private static func nights(_ data: RingData) -> String {
        var rows = ["wake_date,bed_start,bed_end,in_bed_min,asleep_min,efficiency_pct,stages_from,deep_min,light_min,rem_min,awake_min,"
                    + "resting_hr_bpm,hrv_ms,breathing_per_min,breathing_from,spo2_pct,skin_temp_c,sleep_score"]
        for night in data.summary.mainNights.reversed() {
            let ring = night.stageSegments
            let segments = ring.isEmpty ? data.staging[night.startUnix].map { Staging.estimate($0, night: night, model: nil) } ?? [] : ring
            let minutes = { (stage: SleepStage) in
                segments.isEmpty ? nil : segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60
            }
            let efficiency = ring.isEmpty ? Staging.efficiency(segments) : night.efficiency
            let asleep = efficiency.map { Double(night.inBedSeconds) / 60 * $0 / 100 }
            rows.append([
                night.wakeYmd, night.start.formatted(time), night.end.formatted(time), cell(Double(night.inBedSeconds) / 60),
                cell(ring.isEmpty ? asleep : night.asleepSeconds.map { Double($0) / 60 }), cell(efficiency),
                ring.isEmpty ? (segments.isEmpty ? "" : "rules estimate") : "ring",
                cell(minutes(.deep)), cell(minutes(.light)), cell(minutes(.rem)), cell(minutes(.wake)),
                cell(night.rhr), cell(night.hrvMs), cell(night.breathRate, decimals: 1),
                night.breathRate == nil ? "" : night.breathFromHeartbeat == true ? "heartbeat" : "ring",
                cell(night.spo2Typical), cell(night.skinTemp, decimals: 2), cell(night.sleepScore?.score),
            ].joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private static func nightVitals(_ data: RingData) -> String {
        let lanes: [(String, String, KeyPath<Summary.Night.Series, [[Double]]?>, Int)] = [
            ("heart_rate", "bpm", \.hr, 0), ("hrv", "ms", \.hrv, 0), ("spo2", "%", \.spo2, 0),
            ("breathing", "per_min", \.breath, 1), ("skin_temp", "c", \.temp, 2), ("movement", "s", \.motion, 0),
        ]
        var rows = ["time,wake_date,measure,value,unit"]
        for night in data.summary.mainNights.reversed() {
            var readings: [(Date, String)] = []
            for (measure, unit, lane, decimals) in lanes {
                readings += night.points(lane).map { ($0.date, "\(measure),\(cell($0.value, decimals: decimals)),\(unit)") }
            }
            rows += readings.sorted { $0.0 < $1.0 }.map { "\($0.0.formatted(time)),\(night.wakeYmd),\($0.1)" }
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private static func activity(_ data: RingData) -> String {
        var rows = ["date,steps,active_kcal,total_kcal,distance_m,active_min"]
        for day in data.summary.activityDays {
            let totals = day.totals
            rows.append([day.key, cell(totals.steps), cell(totals.activeKcal), cell(totals.totalKcal), cell(totals.distanceM),
                         cell(totals.activeMinutes.map(Double.init))].joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private static let readme = """
        sleepywear export, rewritten after every sync. Times are local, ISO 8601 with the UTC offset.

        sleepywear.sqlite   Everything the ring sent: every event with its raw bytes and decoded JSON (SQLite).
        nights.csv          One row per night. stages_from is "ring", or "rules estimate" when the ring didn't
                            stage the night; breathing_from is "ring", or "heartbeat" when sleepywear read it from
                            the heartbeat's rhythm. Blank means not recorded.
        night_vitals.csv    Each night's readings, about every five minutes: heart_rate, hrv, spo2, breathing,
                            skin_temp, movement. One reading per row.
        daily_activity.csv  One row per day: steps, energy, distance and minutes at 3 METs or more.

        """
}

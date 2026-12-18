import BackgroundTasks
import Foundation
import HealthKit
import Observation
import OuraCore
import SleepywearCore
import UIKit

// The UniFFI bindings predate strict concurrency. A session is internally synchronised
// (channels on the Rust side) and the reports are plain values.
extension RingSession: @retroactive @unchecked Sendable {}
extension PairReport: @retroactive @unchecked Sendable {}
extension SyncReport: @retroactive @unchecked Sendable {}
extension MeasurementSession: @retroactive @unchecked Sendable {}
extension MeasurementStatus: @retroactive @unchecked Sendable {}
extension RingMeasurement: @retroactive @unchecked Sendable {}
extension MeasurementState: @retroactive @unchecked Sendable {}

struct SyncStats: Sendable, Equatable {
    var seconds: Double
    var events: Int
}

/// What the local database knows about the ring, for the home screen.
struct RingSnapshot: Sendable {
    struct EventCount: Sendable, Identifiable {
        let kind: String
        let count: Int
        var id: String { kind }
    }

    var serial: String?
    var hardware: String?
    var firmware: String?
    var lastSync: Date?
    var totalEvents = 0
    var counts: [EventCount] = []

    nonisolated static func read(dbPath: String) -> RingSnapshot? {
        guard FileManager.default.fileExists(atPath: dbPath),
              let json = try? JSONSerialization.jsonObject(with: Data(quickSummaryJson(dbPath: dbPath).utf8)) as? [String: Any],
              json["error"] == nil else { return nil }
        var snapshot = RingSnapshot()
        if let device = json["device"] as? [String: Any] {
            snapshot.serial = device["serial"] as? String
            snapshot.hardware = device["hardware_id"] as? String
            snapshot.firmware = device["firmware"] as? String
            if let unix = (device["last_sync_unix"] as? NSNumber)?.doubleValue, unix > 0 {
                snapshot.lastSync = Date(timeIntervalSince1970: unix)
            }
        }
        snapshot.totalEvents = (json["total_events"] as? NSNumber)?.intValue ?? 0
        snapshot.counts = (json["event_counts"] as? [[String: Any]] ?? []).compactMap {
            guard let kind = $0["kind"] as? String, let count = ($0["count"] as? NSNumber)?.intValue else { return nil }
            return EventCount(kind: kind, count: count)
        }
        .sorted { $0.count > $1.count }
        return snapshot
    }
}

private final class ProgressRelay: SyncProgressListener, Sendable {
    private let report: @Sendable (String, UInt64, UInt32) -> Void
    init(_ report: @escaping @Sendable (String, UInt64, UInt32) -> Void) { self.report = report }
    func onProgress(stage: String, bytesLeft: UInt64, eventsSynced: UInt32) { report(stage, bytesLeft, eventsSynced) }
}

/// Owns the pairing key and runs every ring operation, one at a time.
@MainActor
@Observable
final class RingStore {
    enum Activity: Equatable {
        case idle
        case working(String)
        case failed(String)
    }

    private(set) var keyHex: String?
    private(set) var serial: String?
    private(set) var activity = Activity.idle
    private(set) var snapshot: RingSnapshot?
    /// Sleep, heart and activity, recomputed from the database after every sync.
    private(set) var data: RingData?
    private(set) var isLoadingData = false
    /// Why the data screens are empty when the database couldn't be read.
    private(set) var dataProblem: String?
    /// Where the iCloud copy of the ring database stands.
    enum CloudState: Equatable {
        case unknown
        case unavailable
        case backingUp
        case backedUp(Date)
        case restoring
        case failed(String)
    }
    private(set) var cloud = CloudState.unknown
    /// Each measurement's mode as the ring last reported it; nil until it has been asked.
    private(set) var measurements: [MeasurementStatus]? = RingStore.savedMeasurements() {
        didSet { if !isDemo { Self.save(measurements) } }
    }
    /// Age, sex, height and weight, which the energy and distance estimates scale to; nil until entered.
    private(set) var bodyProfile: BodyProfile? = BodyProfile.load(dbPath: RingStore.dbPath)
    /// A key minted moments ago that the user has not yet confirmed backing up.
    private(set) var unconfirmedKey: String?
    /// When this iPhone first paired with (or was given the key to) the ring.
    private(set) var pairedAt = UserDefaults.standard.object(forKey: RingStore.pairedAtDefaultsKey) as? Date
    /// How long the last sync took and how many events it brought over.
    private(set) var lastSyncStats = RingStore.savedSyncStats()
    /// How far the sync under way has got, 0–1; nil when no sync is running or its size isn't known yet.
    private(set) var syncProgress: Double?
    /// Whether the database is copied to private iCloud after each sync.
    var backsUpToCloud = UserDefaults.standard.object(forKey: RingStore.backupDefaultsKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(backsUpToCloud, forKey: Self.backupDefaultsKey)
            if backsUpToCloud { Task { await backUpToCloud() } }
        }
    }
    /// Whether iOS may wake the app to sync while it isn't open. Off unless turned on: every
    /// sync costs battery on both the iPhone and the ring.
    var syncsInBackground = UserDefaults.standard.bool(forKey: RingStore.backgroundSyncDefaultsKey) {
        didSet {
            UserDefaults.standard.set(syncsInBackground, forKey: Self.backgroundSyncDefaultsKey)
            scheduleBackgroundSync()
        }
    }
    nonisolated static let backgroundSyncTask = "com.jonathanng.sleepywear.sync"
    /// Whether a folder of files another app can read is kept up to date after each sync (see `ExportFolder`).
    var keepsExportFolder = UserDefaults.standard.bool(forKey: RingStore.exportFolderDefaultsKey) {
        didSet {
            UserDefaults.standard.set(keepsExportFolder, forKey: Self.exportFolderDefaultsKey)
            if keepsExportFolder { Task { await updateExportFolder() } }
        }
    }
    /// Where the folder was last written, and when; nil until it has been.
    private(set) var exportFolder: (url: URL, at: Date)?
    private(set) var exportFolderProblem: String?
    /// Whether nights and days are written to Apple Health after each sync (see `HealthSync`).
    /// Switched on only from `HealthAccessView`, which says what is written before Health asks.
    private(set) var writesToHealth = UserDefaults.standard.bool(forKey: RingStore.healthDefaultsKey) {
        didSet { UserDefaults.standard.set(writesToHealth, forKey: Self.healthDefaultsKey) }
    }
    /// When Health was last written; nil until it has been, or after it was switched back on.
    private(set) var healthWrittenAt = UserDefaults.standard.object(forKey: RingStore.healthWrittenAtDefaultsKey) as? Date {
        didSet { UserDefaults.standard.set(healthWrittenAt, forKey: Self.healthWrittenAtDefaultsKey) }
    }
    private(set) var healthProblem: String?
    private(set) var isWritingHealth = false
    /// True while the phone is still looking for the ring, the one stage that can be abandoned safely.
    private(set) var isSearching = false
    private var currentLink: RingLink?

    var isBusy: Bool {
        if case .working = activity { true } else { false }
    }

    var isPaired: Bool { keyHex != nil || isDemo }

    /// Sample data instead of a ring, so the app can be tried (and reviewed) without one.
    /// Nothing about a real pairing is touched while it is on.
    private(set) var isDemo = UserDefaults.standard.bool(forKey: RingStore.demoDefaultsKey) {
        didSet { UserDefaults.standard.set(isDemo, forKey: Self.demoDefaultsKey) }
    }
    private static let demoDefaultsKey = "demo.on"

    private static let serialDefaultsKey = "ring.serial"
    private static let pairedAtDefaultsKey = "ring.pairedAt"
    private static let syncStatsDefaultsKey = "ring.lastSyncStats"
    private static let backupDefaultsKey = "cloud.backupOn"
    private static let backgroundSyncDefaultsKey = "sync.background"
    private static let exportFolderDefaultsKey = "export.folder"
    private static let healthDefaultsKey = "health.write"
    private static let healthWrittenAtDefaultsKey = "health.writtenAt"
    private static let searchingStage = "Looking for your ring…"

    /// Size of the database and its write-ahead log on this iPhone.
    var databaseBytes: Int64 {
        ["", "-wal"].reduce(0) { total, suffix in
            total + ((try? FileManager.default.attributesOfItem(atPath: Self.dbPath + suffix)[.size] as? Int64) ?? 0)
        }
    }

    nonisolated static let dbPath: String = {
        let directory = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "sleepywear.db").path
    }()

    init() {
        let saved = RingKeychain.load()
        keyHex = saved?.keyHex
        if DemoData.launchedForDemo { isDemo = true }
        serial = saved?.serial ?? UserDefaults.standard.string(forKey: Self.serialDefaultsKey)
        Task {
            await restoreFromCloudIfNeeded()
            await refreshSnapshot()
        }
    }

    // MARK: Operations

    /// Adopt a factory-reset ring: mint a key on this iPhone and install it.
    func pair() async {
        guard let report = await withRing("Installing a pairing key…", { try await $0.pair(existingKeyHex: nil) }) else { return }
        // Persist before anything else: this is the only copy of the key.
        RingKeychain.save(.init(keyHex: report.keyHex, serial: report.serial))
        keyHex = report.keyHex
        remember(serial: report.serial)
        rememberPairing()
        unconfirmedKey = report.keyHex
        Haptics.success()
        // A ring paired here starts with most measurements off; nothing else will turn them on.
        await enableAllMeasurements()
    }

    /// Use a key that already exists (exported from another app or a desktop pairing).
    /// Returns false when the text is not a 16-byte hex key.
    func adopt(key: String) -> Bool {
        guard let normalised = Self.normalise(key: key) else { return false }
        RingKeychain.save(.init(keyHex: normalised, serial: nil))
        keyHex = normalised
        rememberPairing()
        return true
    }

    func confirmKeyBackedUp() {
        unconfirmedKey = nil
    }

    func setBodyProfile(_ profile: BodyProfile) async {
        do {
            try profile.save(dbPath: Self.dbPath)
            bodyProfile = profile
            await refreshSnapshot()
        } catch {
            dataProblem = "Couldn't save your details: \(error.localizedDescription)"
        }
    }

    func startDemo() {
        isDemo = true
        Task { await refreshSnapshot() }
    }

    func exitDemo() {
        isDemo = false
        data = nil
        snapshot = nil
        measurements = Self.savedMeasurements()
        Task { await refreshSnapshot() }
    }

    func sync(link: RingLink = RingLink()) async {
        if isDemo { return await demoSync() }
        // A second request while one runs must not reset the running sync's progress.
        guard let keyHex, !isBusy else { return }
        let relay = ProgressRelay { [weak self] stage, bytesLeft, events in
            Task { @MainActor in self?.show(stage: stage, bytesLeft: bytesLeft, events: events) }
        }
        let dbPath = Self.dbPath
        let started = Date.now
        syncTotalBytes = nil
        defer { syncProgress = nil }
        guard let report = await withRing("Authenticating…", link: link, {
            try await $0.sync(dbPath: dbPath, keyHex: keyHex, progress: relay)
        }) else { return }
        remember(serial: report.serial)
        lastSyncStats = SyncStats(seconds: Date.now.timeIntervalSince(started), events: Int(report.eventsSynced))
        UserDefaults.standard.set([lastSyncStats!.seconds, Double(lastSyncStats!.events)], forKey: Self.syncStatsDefaultsKey)
        await refreshSnapshot()
        Haptics.success()
        Task { await backUpToCloud() }
        Task { await updateExportFolder() }
        Task { await writeToHealth() }
    }

    /// Writes what changed since the last write to Apple Health, when it's switched on.
    func writeToHealth() async {
        guard writesToHealth, !isDemo, !isWritingHealth, let data else { return }
        isWritingHealth = true
        defer { isWritingHealth = false }
        // Two days back, so a night the ring finishes analysing later, or a day still counting, is rewritten.
        let since = healthWrittenAt?.addingTimeInterval(-2 * 24 * 3600) ?? .distantPast
        do {
            try await HealthSync.write(data, since: since)
            healthWrittenAt = .now
            healthProblem = nil
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            // Health can't be written while the iPhone is locked, as in a background sync; the next sync catches up.
        } catch {
            healthProblem = "Couldn't write to Health: \(error.localizedDescription)"
        }
    }

    /// Asks for access, then writes the whole history: whatever sleepywear wrote before is replaced.
    /// Sample data never reaches Health; the switch still turns on, so the flow can be tried.
    func startWritingToHealth() async {
        do {
            try await HealthSync.requestAccess()
        } catch {
            healthProblem = "Couldn't ask for Health access: \(error.localizedDescription)"
            return
        }
        healthProblem = nil
        healthWrittenAt = nil
        writesToHealth = true
        await writeToHealth()
    }

    /// Stops writing. What's already in Health stays there; Health is where it's deleted.
    func stopWritingToHealth() {
        writesToHealth = false
        healthProblem = nil
    }

    /// Rewrites the export folder from the data on screen, when it's switched on.
    func updateExportFolder() async {
        guard keepsExportFolder, !isDemo, let data else { return }
        let dbPath = Self.dbPath
        let result = await Task.detached { Result { try ExportFolder.write(dbPath: dbPath, data: data) } }.value
        switch result {
        case .success(let url):
            exportFolder = (url, .now)
            exportFolderProblem = nil
        case .failure(let error):
            exportFolderProblem = "Couldn't write the folder: \(error.localizedDescription)"
        }
    }

    /// Asks iOS for the next background sync, or withdraws the request when background sync is off.
    /// iOS picks the actual time, and runs it less often the less the app is used.
    func scheduleBackgroundSync() {
        guard syncsInBackground, keyHex != nil, !isDemo else {
            return BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundSyncTask)
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundSyncTask)
        request.earliestBeginDate = .now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// One sync while the app isn't open, straight to the ring last reached. Gives up quietly if the
    /// ring isn't in range: a failure nobody watched shouldn't greet them when they open the app.
    func backgroundSync() async {
        scheduleBackgroundSync()
        guard syncsInBackground, !isDemo, !isBusy, let ring = RingLink.knownRing else { return }
        await withTaskCancellationHandler {
            await sync(link: RingLink(known: ring))
        } onCancel: {
            Task { @MainActor in self.cancelSearch() }
        }
        dismissFailure()
    }

    // MARK: Measurements

    /// Asks the ring which measurements are running.
    func readMeasurements() async {
        if isDemo { return demoMeasurements { $0 } }
        guard let keyHex else { return }
        await withMeasurements("Reading measurements…") { try await $0.read(keyHex: keyHex) }
    }

    func setMeasurement(_ measurement: RingMeasurement, on: Bool) async {
        if isDemo {
            return demoMeasurements { status in
                status.measurement == measurement ? MeasurementStatus(measurement: measurement, state: on ? .on : .off) : status
            }
        }
        guard let keyHex else { return }
        await withMeasurements(on ? "Turning it on…" : "Turning it off…") {
            try await $0.set(keyHex: keyHex, measurement: measurement, on: on)
        }
    }

    func enableAllMeasurements() async {
        if isDemo {
            return demoMeasurements { $0.state == .unavailable ? $0 : MeasurementStatus(measurement: $0.measurement, state: .on) }
        }
        guard let keyHex else { return }
        await withMeasurements("Turning measurements on…") { try await $0.enableAll(keyHex: keyHex) }
    }

    /// Wipes the ring. Only the ring whose serial this iPhone knows can be wiped.
    func factoryReset() async {
        guard let keyHex, let serial else {
            activity = .failed("Sync once first, so the ring's serial is known and the right ring gets wiped.")
            return
        }
        guard await withRing("Wiping the ring…", {
            try await $0.factoryReset(keyHex: keyHex, confirmSerial: serial)
        }) != nil else { return }
        forget()
    }

    /// Drops the key (on every device signed in to this iCloud account) and the local data.
    /// The ring itself is untouched and stays locked to the old key.
    func forget() {
        if isDemo { return exitDemo() }
        RingKeychain.delete()
        // A backup of a forgotten or wiped ring would restore a stale sync cursor later.
        if let serial { Task { await CloudBackup.delete(serial: serial) } }
        cloud = .unknown
        keyHex = nil
        unconfirmedKey = nil
        serial = nil
        snapshot = nil
        measurements = nil
        pairedAt = nil
        lastSyncStats = nil
        UserDefaults.standard.removeObject(forKey: Self.pairedAtDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.syncStatsDefaultsKey)
        data = nil
        dataProblem = nil
        UserDefaults.standard.removeObject(forKey: Self.serialDefaultsKey)
        RingLink.knownRing = nil
        scheduleBackgroundSync()
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: Self.dbPath + suffix)
        }
    }

    func dismissFailure() {
        if case .failed = activity { activity = .idle }
    }

    /// Stops looking for the ring. Once connected, an operation runs to the end so the ring is never left half-written.
    func cancelSearch() {
        guard isSearching else { return }
        currentLink?.cancelConnect()
    }

    // MARK: Internals

    private func withRing<T: Sendable>(_ label: String, link: RingLink = RingLink(),
                                       _ operation: @MainActor (RingSession) async throws -> T) async -> T? {
        let session = RingSession(writer: link)
        return await connected(link, label: label, onFrame: { session.pushFrame(data: $0) },
                               onDrop: { session.cancel(reason: $0) }) { try await operation(session) }
    }

    private func withMeasurements(_ label: String,
                                  _ operation: @MainActor (MeasurementSession) async throws -> [MeasurementStatus]) async {
        let link = RingLink()
        let session = MeasurementSession(writer: link)
        if let statuses = await connected(link, label: label, onFrame: { session.pushFrame(data: $0) }, onDrop: { _ in },
                                          { try await operation(session) }) {
            measurements = statuses
        }
    }

    /// Connects, runs one operation over the link, and always disconnects afterwards.
    private func connected<T: Sendable>(_ link: RingLink, label: String,
                                        onFrame: @escaping @Sendable (Data) -> Void,
                                        onDrop: @escaping @Sendable (String) -> Void,
                                        _ operation: @MainActor () async throws -> T) async -> T? {
        guard !isBusy else { return nil }
        activity = .working(Self.searchingStage)
        currentLink = link
        isSearching = true
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            link.disconnect()
            currentLink = nil
            isSearching = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
        do {
            try await link.connect(
                onStage: { [weak self] stage in Task { @MainActor in self?.activity = .working(stage) } },
                onFrame: onFrame,
                onDrop: onDrop
            )
            isSearching = false
            activity = .working(label)
            let value = try await operation()
            activity = .idle
            return value
        } catch is CancellationError {
            activity = .idle
            return nil
        } catch {
            activity = .failed(Self.describe(error))
            Haptics.failure()
            return nil
        }
    }

    private func show(stage: String, bytesLeft: UInt64, events: UInt32) {
        guard isBusy else { return }
        switch stage {
        case "auth": activity = .working("Authenticating…")
        case "setup": activity = .working("Preparing the ring…")
        default:
            if bytesLeft > 0 {
                let total = max(syncTotalBytes ?? bytesLeft, bytesLeft)
                syncTotalBytes = total
                syncProgress = 1 - Double(bytesLeft) / Double(total)
            }
            // Progress shows as a share; the count is in readings, the unit the rest of the app uses.
            activity = .working("Syncing · \(events.formatted()) \(events == 1 ? "reading" : "readings")")
        }
    }

    private var syncTotalBytes: UInt64?

    /// A sync that only looks like one: the sample data is made fresh, as if just read.
    private func demoSync() async {
        guard !isBusy else { return }
        let started = Date.now
        for step in 0...10 {
            activity = .working("Syncing")
            syncProgress = Double(step) / 10
            try? await Task.sleep(for: .milliseconds(120))
        }
        syncProgress = nil
        activity = .idle
        lastSyncStats = SyncStats(seconds: Date.now.timeIntervalSince(started), events: 6204)
        await refreshSnapshot()
        Haptics.success()
    }

    private func demoMeasurements(_ change: (MeasurementStatus) -> MeasurementStatus) {
        let current = measurements ?? Self.measurementOrder.map {
            MeasurementStatus(measurement: $0, state: $0 == .cardioPpg ? .unavailable : .on)
        }
        measurements = current.map(change)
    }

    private func rememberPairing() {
        pairedAt = .now
        UserDefaults.standard.set(pairedAt, forKey: Self.pairedAtDefaultsKey)
    }

    private static func savedSyncStats() -> SyncStats? {
        guard let values = UserDefaults.standard.array(forKey: syncStatsDefaultsKey) as? [Double], values.count == 2 else { return nil }
        return SyncStats(seconds: values[0], events: Int(values[1]))
    }

    private func remember(serial: String) {
        guard !serial.isEmpty else { return }
        let changed = self.serial != serial
        self.serial = serial
        UserDefaults.standard.set(serial, forKey: Self.serialDefaultsKey)
        // Keep the serial beside the key in iCloud Keychain, so another iPhone knows which ring it opens.
        if changed, let keyHex { RingKeychain.save(.init(keyHex: keyHex, serial: serial)) }
    }

    /// On a fresh install where iCloud Keychain already supplied the key, bring the history too.
    private func restoreFromCloudIfNeeded() async {
        guard keyHex != nil, !isDemo, let serial, !FileManager.default.fileExists(atPath: Self.dbPath) else { return }
        guard await CloudBackup.isAvailable() else { cloud = .unavailable; return }
        cloud = .restoring
        do {
            cloud = try await CloudBackup.restore(serial: serial, to: Self.dbPath).map(CloudState.backedUp) ?? .unknown
        } catch {
            cloud = .failed(error.localizedDescription)
        }
    }

    private func backUpToCloud() async {
        guard backsUpToCloud, !isDemo, let serial, cloud != .backingUp else { return }
        guard await CloudBackup.isAvailable() else { cloud = .unavailable; return }
        cloud = .backingUp
        do {
            try await CloudBackup.upload(dbPath: Self.dbPath, serial: serial)
            cloud = .backedUp(.now)
        } catch {
            cloud = .failed(error.localizedDescription)
        }
    }

    private func refreshSnapshot() async {
        if isDemo {
            data = try? DemoData.make()
            snapshot = DemoData.snapshot()
            return
        }
        let dbPath = Self.dbPath
        isLoadingData = true
        defer { isLoadingData = false }
        snapshot = await Task.detached { RingSnapshot.read(dbPath: dbPath) }.value
        if serial == nil, let known = snapshot?.serial { remember(serial: known) }
        // Nothing synced yet is the normal first-run state, not a problem to report.
        guard snapshot != nil else { return }
        let loaded = await Task.detached { Result { try RingData.load(dbPath: dbPath) } }.value
        switch loaded {
        case .success(let data):
            self.data = data
            dataProblem = nil
        case .failure(let error):
            dataProblem = "Couldn't read your ring data: \(error.localizedDescription)"
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case SyncError.Failed(let message): message
        case SyncError.Interrupted(let reason): reason
        case SyncError.Storage(_, _, _, let message, _, _): "Couldn't save ring data: \(message)"
        case MeasurementError.Failed(let message): message
        default: error.localizedDescription
        }
    }

    // Last-known measurement states, so the Ring tab has something to show before the ring is asked again.
    private static let measurementsDefaultsKey = "ring.measurements"
    private static let measurementOrder: [RingMeasurement] = [.daytimeHeartRate, .bloodOxygen, .realSteps, .exerciseHeartRate, .cardioPpg]
    private static let stateOrder: [MeasurementState] = [.off, .on, .unavailable]

    private static func savedMeasurements() -> [MeasurementStatus]? {
        guard let codes = UserDefaults.standard.array(forKey: measurementsDefaultsKey) as? [Int],
              codes.count == measurementOrder.count, codes.allSatisfy(stateOrder.indices.contains) else { return nil }
        return zip(measurementOrder, codes).map { MeasurementStatus(measurement: $0, state: stateOrder[$1]) }
    }

    private static func save(_ statuses: [MeasurementStatus]?) {
        let codes = statuses.map { statuses in
            measurementOrder.map { measurement in
                stateOrder.firstIndex(of: statuses.first { $0.measurement == measurement }?.state ?? .unavailable) ?? 2
            }
        }
        UserDefaults.standard.set(codes, forKey: measurementsDefaultsKey)
    }

    /// 32 hex characters, tolerating the spaces, colons and line breaks a copied key picks up.
    static func normalise(key: String) -> String? {
        let hex = key.lowercased().filter(\.isHexDigit)
        let stripped = key.filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
        return hex.count == 32 && stripped.count == 32 ? hex : nil
    }
}

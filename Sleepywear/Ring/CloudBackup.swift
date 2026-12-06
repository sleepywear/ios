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

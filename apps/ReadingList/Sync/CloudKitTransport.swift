import Foundation
import CloudKit

/// Initialize only after the owner configures a signed build and opts into cloud.
/// ReadingEvent JSON is the entire uploaded schema; local receipts never enter it.
public final class CloudKitTransport: CloudTransport, @unchecked Sendable {
    private let container: CKContainer
    private let database: CKDatabase
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var needsConfirmedAccount = false
    private var observer: NSObjectProtocol?

    public init(containerIdentifier: String) {
        container = CKContainer(identifier: containerIdentifier)
        database = container.privateCloudDatabase
        observer = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: nil) { [weak self] _ in
            self?.invalidateAccount()
        }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    private func invalidateAccount() {
        lock.lock(); defer { lock.unlock() }
        generation &+= 1; needsConfirmedAccount = true
    }
    private func accountGeneration() -> UInt64 { lock.lock(); defer { lock.unlock() }; return generation }
    private func isAccountUnconfirmed() -> Bool { lock.lock(); defer { lock.unlock() }; return needsConfirmedAccount }
    private func confirmAccount(_ expectedGeneration: UInt64) throws {
        lock.lock(); defer { lock.unlock() }
        guard generation == expectedGeneration else { throw CloudSyncError.accountChanged }
        needsConfirmedAccount = false
    }

    public func accountState() async throws -> CloudAccountState {
        let start = accountGeneration()
        do {
            let status = try await container.accountStatus()
            guard accountGeneration() == start else { throw CloudSyncError.accountChanged }
            switch status {
            case .available:
                let recordID = try await container.userRecordID()
                try confirmAccount(start)
                return .available(recordID.recordName)
            case .noAccount, .restricted: return .signedOut
            case .couldNotDetermine, .temporarilyUnavailable:
                if isAccountUnconfirmed() { throw CloudSyncError.accountChanged }
                return .unavailable
            @unknown default: throw CloudSyncError.accountChanged
            }
        } catch {
            if isAccountUnconfirmed() || accountGeneration() != start { throw CloudSyncError.accountChanged }
            if let failure = error as? CloudSyncError { throw failure }
            if let ck = error as? CKError, ck.code == .notAuthenticated { return .signedOut }
            return .unavailable
        }
    }

    /// Account-specific names also stop an in-flight account swap from writing to
    /// the new account's ordinary zone. Upload never creates a missing zone.
    private func zoneID(_ accountID: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "ReadingEvents-\(OpaqueIdentity.hash(accountID))", ownerName: CKCurrentUserDefaultName)
    }
    private func check(_ accountID: String, generation expected: UInt64) async throws {
        guard accountGeneration() == expected else { throw CloudSyncError.accountChanged }
        let state = try await accountState()
        guard accountGeneration() == expected else { throw CloudSyncError.accountChanged }
        if state == .unavailable { throw CloudSyncError.unavailable }
        guard state == .available(accountID) else { throw CloudSyncError.accountChanged }
    }

    public func prepare(accountID: String) async throws {
        let start = accountGeneration()
        try await check(accountID, generation: start)
        do {
            do { _ = try await database.recordZone(for: zoneID(accountID)) }
            catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                try await check(accountID, generation: start)
                _ = try await database.save(CKRecordZone(zoneID: zoneID(accountID)))
                try await check(accountID, generation: start)
                // Recreated zones need all locally acknowledged history replayed.
                throw CloudSyncError.zoneMissing
            }
            try await check(accountID, generation: start)
        } catch { throw mapped(error) }
    }

    public func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult {
        let start = accountGeneration()
        try await check(accountID, generation: start)
        let zone = zoneID(accountID)
        let records = try events.map { event -> CKRecord in
            try event.validate()
            let record = CKRecord(recordType: "ReadingEvent", recordID: CKRecord.ID(recordName: event.id, zoneID: zone))
            record["payload"] = try JSONEncoder().encode(event) as CKRecordValue
            return record
        }
        do {
            let result = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
            try await check(accountID, generation: start)
            var acknowledged = Set<String>()
            var retryAfter: TimeInterval?
            var failure: CloudSyncError?
            for event in events {
                let id = CKRecord.ID(recordName: event.id, zoneID: zone)
                guard let outcome = result.saveResults[id] else { continue }
                switch outcome {
                case .success(let record):
                    if (try? Self.decode(record)) == event { acknowledged.insert(event.id) }
                    else { failure = .conflictingEvent }
                case .failure(let error):
                    if let ck = error as? CKError, ck.code == .serverRecordChanged,
                       let server = ck.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord {
                        if (try? Self.decode(server)) == event { acknowledged.insert(event.id) }
                        else { failure = .conflictingEvent }
                    } else if let ck = error as? CKError, let wait = ck.retryAfterSeconds {
                        retryAfter = max(retryAfter ?? 0, wait)
                    }
                }
            }
            return CloudUploadResult(acknowledged: acknowledged, retryAfter: retryAfter, failure: failure)
        } catch { throw mapped(error) }
    }

    public func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage {
        let start = accountGeneration()
        try await check(accountID, generation: start)
        let changeToken: CKServerChangeToken?
        do {
            changeToken = try token.map { data in
                guard let decoded = try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data) else { throw CloudSyncError.tokenExpired }
                return decoded
            }
        } catch { throw CloudSyncError.tokenExpired }
        do {
            let result = try await database.recordZoneChanges(inZoneWith: zoneID(accountID), since: changeToken, desiredKeys: ["payload"], resultsLimit: 200)
            try await check(accountID, generation: start)
            // The app never deletes immutable events. Unexpected deletion is an
            // integrity failure: leave the old token and local history intact.
            guard result.deletions.isEmpty else { throw CloudSyncError.invalidRecord }
            var events: [ReadingEvent] = []
            for (_, modification) in result.modificationResultsByID {
                events.append(try Self.decode(modification.get().record))
            }
            let encoded = try NSKeyedArchiver.archivedData(withRootObject: result.changeToken, requiringSecureCoding: true)
            return CloudPage(events: events, token: encoded, moreComing: result.moreComing)
        } catch { throw mapped(error) }
    }

    static func decode(_ record: CKRecord) throws -> ReadingEvent {
        guard record.recordType == "ReadingEvent", let data = record["payload"] as? Data else { throw CloudSyncError.invalidRecord }
        struct Version: Decodable { var schemaVersion: Int? }
        let version = try JSONDecoder().decode(Version.self, from: data).schemaVersion
        guard version == nil || (2...4).contains(version!) else { throw LibraryError.unsupportedVersion }
        let event = try JSONDecoder().decode(ReadingEvent.self, from: data)
        try event.validate()
        guard event.id == record.recordID.recordName else { throw CloudSyncError.invalidRecord }
        return event
    }
    private func mapped(_ error: Error) -> Error {
        guard let ck = error as? CKError else { return error }
        switch ck.code {
        case .changeTokenExpired: return CloudSyncError.tokenExpired
        case .zoneNotFound, .userDeletedZone: return CloudSyncError.zoneMissing
        case .notAuthenticated: return CloudSyncError.accountChanged
        default: return CloudSyncError.transient(retryAfter: ck.retryAfterSeconds)
        }
    }
}

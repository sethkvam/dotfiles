import Foundation
import CSQLite

public struct StoreSnapshot: Codable, Equatable, Sendable {
    public var version = 4
    public var summaryLedger: SummaryLedgerState?
    public var localTexts: LocalTextLibrary?
    public var accountID: String
    public var deviceID: String
    public var clock: Int64 = 0
    public var events: [ReadingEvent] = []
    public var pendingEventIDs: Set<String> = []
    public var cloudToken: Data?
    public var local: [String: String] = [:]
    public init(accountID: String, deviceID: String = UUID().uuidString) {
        self.accountID = accountID; self.deviceID = deviceID
    }
    public mutating func insert(_ event: ReadingEvent, enqueue: Bool) throws {
        try event.validate()
        if let previous = events.first(where: { $0.id == event.id }) {
            guard previous == event else { throw LibraryError.conflictingEvent }
            return
        }
        events.append(event)
        clock = max(clock, event.clock)
        if enqueue { pendingEventIDs.insert(event.id) }
    }
}

/// One transactional SQLite envelope intentionally keeps event/outbox/source checkpoint commits inseparable.
/// The Mac helper additionally holds a lifetime process lock; views never open its store.
public final class LibraryStore: @unchecked Sendable {
    public let url: URL
    public let accountID: String
    private var database: OpaquePointer?
    private let lock = NSRecursiveLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    public init(url: URL, accountID: String) throws {
        self.url = url; self.accountID = accountID
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let database { sqlite3_close(database) }; database = nil
            throw LibraryError.storage("open")
        }
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            sqlite3_busy_timeout(database, 5000)
            try execute("PRAGMA journal_mode=WAL")
            try execute("PRAGMA synchronous=FULL")
            try execute("CREATE TABLE IF NOT EXISTS library (id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL)")
            try transaction { _ in () }
        } catch { sqlite3_close(database); database = nil; throw error }
    }
    deinit { sqlite3_close(database) }
    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw LibraryError.storage("SQLite transaction") }
    }
    private func load() throws -> StoreSnapshot {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT payload FROM library WHERE id=1", -1, &statement, nil) == SQLITE_OK else { throw LibraryError.storage("read") }
        defer { sqlite3_finalize(statement) }
        let result = sqlite3_step(statement)
        if result == SQLITE_DONE { return StoreSnapshot(accountID: accountID) }
        guard result == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { throw LibraryError.storage("read") }
        var snapshot = try decoder.decode(StoreSnapshot.self, from: Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
        guard (1...4).contains(snapshot.version) else { throw LibraryError.unsupportedVersion }
        guard snapshot.accountID == accountID else { throw LibraryError.wrongAccount }
        snapshot.version = 4 // Atomic envelope-only migration; every existing field is retained.
        return snapshot
    }
    public func snapshot() throws -> StoreSnapshot {
        lock.lock(); defer { lock.unlock() }
        return try load()
    }
    @discardableResult public func transaction<T>(_ body: (inout StoreSnapshot) throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do {
            var state = try load()
            let result = try body(&state)
            guard state.accountID == accountID, state.version == 4 else { throw LibraryError.wrongAccount }
            let bytes = try encoder.encode(state)
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "INSERT OR REPLACE INTO library(id,payload) VALUES(1,?)", -1, &statement, nil) == SQLITE_OK else { throw LibraryError.storage("write") }
            defer { sqlite3_finalize(statement) }
            let bind = bytes.withUnsafeBytes { sqlite3_bind_blob(statement, 1, $0.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            guard bind == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else { throw LibraryError.storage("write") }
            try execute("COMMIT")
            return result
        } catch { try? execute("ROLLBACK"); throw error }
    }
    public func merge(_ events: [ReadingEvent], enqueue: Bool) throws {
        try transaction { state in for event in events { try state.insert(event, enqueue: enqueue) } }
    }
    public func decide(url: String, occurrenceID: String, state desired: ReadingState,
                       requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try transaction { snapshot in
            if let existing = snapshot.events.first(where: { $0.id == requestID }) {
                guard existing.kind == .decision, existing.url == url, existing.occurrenceID == occurrenceID, existing.state == desired else { throw LibraryError.conflictingEvent }
                return existing
            }
            guard snapshot.events.contains(where: { $0.kind == .occurrence && $0.url == url && $0.occurrenceID == occurrenceID }) else { throw LibraryError.missingOccurrence }
            // Delayed commands retain their observed occurrence even if a newer one arrived.
            guard snapshot.clock < Int64.max else { throw LibraryError.clockExhausted }
            let event = ReadingEvent(id: requestID, url: url, kind: .decision, occurrenceID: occurrenceID,
                                     occurredAt: Date(), clock: snapshot.clock + 1, deviceID: snapshot.deviceID, state: desired)
            try snapshot.insert(event, enqueue: true)
            return event
        }
    }
    public func undo(eventID: String, requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try transaction { snapshot in
            if let existing = snapshot.events.first(where: { $0.id == requestID }) {
                guard existing.kind == .undo, existing.targetEventID == eventID else { throw LibraryError.conflictingEvent }
                return existing
            }
            guard let original = snapshot.events.first(where: { $0.id == eventID && $0.kind == .decision && $0.deviceID == snapshot.deviceID }) else { throw LibraryError.missingDecision }
            guard snapshot.clock < Int64.max else { throw LibraryError.clockExhausted }
            let event = ReadingEvent(id: requestID, url: original.url, kind: .undo, occurrenceID: original.occurrenceID,
                                     occurredAt: Date(), clock: snapshot.clock + 1, deviceID: snapshot.deviceID, targetEventID: eventID)
            try snapshot.insert(event, enqueue: true)
            return event
        }
    }
}

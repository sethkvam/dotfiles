import Foundation
import CSQLite

/// Account-owned device content and durable work. Never part of cloud or library events.
public final class ContentCache: @unchecked Sendable {
    public let accountID: String
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    public static let bodyLimit = 512 * 1024
    public init(url: URL, accountID: String) throws {
        self.accountID = accountID
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }; db = nil; throw LibraryError.storage("cache open")
        }
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            sqlite3_busy_timeout(db, 5000)
            try sql("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS owner (id INTEGER PRIMARY KEY CHECK(id=1), account TEXT NOT NULL); CREATE TABLE IF NOT EXISTS content (url TEXT PRIMARY KEY, payload BLOB NOT NULL, updated REAL NOT NULL); CREATE TABLE IF NOT EXISTS seen (url TEXT PRIMARY KEY); CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            try sql("BEGIN IMMEDIATE")
            do {
                let statement = try prepare("SELECT account FROM owner WHERE id=1")
                let result = sqlite3_step(statement)
                let existing = result == SQLITE_ROW ? String(cString: sqlite3_column_text(statement, 0)) : nil
                sqlite3_finalize(statement)
                if let existing { guard existing == accountID else { throw LibraryError.wrongAccount } }
                else {
                    let insert = try prepare("INSERT INTO owner VALUES(1,?)"); defer { sqlite3_finalize(insert) }
                    bind(accountID, to: insert, at: 1); try step(insert)
                }
                // Earlier X records were only live-embed URLs, never readable copies.
                for var value in try all() where value.snapshot?.extractorVersion.hasPrefix("x-official-embed-reference") == true {
                    value.snapshot = nil
                    value.fetch = ContentFetch(url: value.url, status: .unavailable,
                        message: "An older X embed was not a saved copy. Download now to try saving this post.")
                    try saveUnlocked(value)
                }
                // Running jobs were interrupted. Their durable intent survives restart.
                for var value in try all() where value.fetch?.status == .loading {
                    let exhausted = (value.fetch?.attempts ?? 0) >= 3
                    value.fetch?.status = exhausted ? (value.snapshot == nil ? .failure : .stale) : .queued
                    value.fetch?.message = "The previous download was interrupted. Resuming when connected."
                    value.fetch?.retryAt = nil
                    try saveUnlocked(value)
                }
                try sql("COMMIT")
            } catch { try? sql("ROLLBACK"); throw error }
        } catch { sqlite3_close(db); db = nil; throw error }
    }
    deinit { sqlite3_close(db) }
    private func sql(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw LibraryError.storage("cache transaction") }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw LibraryError.storage("cache query") }
        return s
    }
    private func bind(_ value: String, to s: OpaquePointer, at index: Int32) {
        _ = value.withCString { sqlite3_bind_text(s, index, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
    }
    private func step(_ s: OpaquePointer) throws {
        guard sqlite3_step(s) == SQLITE_DONE else { throw LibraryError.storage("cache write") }
    }
    private func decode(_ s: OpaquePointer) throws -> ContentReply {
        guard let bytes = sqlite3_column_blob(s, 0) else { throw LibraryError.storage("cache record") }
        let value = try JSONDecoder().decode(ContentReply.self, from: Data(bytes: bytes, count: Int(sqlite3_column_bytes(s, 0))))
        guard value.accountID == accountID else { throw LibraryError.wrongAccount }
        return value
    }
    private func all() throws -> [ContentReply] {
        let s = try prepare("SELECT payload FROM content"); defer { sqlite3_finalize(s) }
        var rows: [ContentReply] = []
        while sqlite3_step(s) == SQLITE_ROW { rows.append(try decode(s)) }
        return rows
    }
    public func read(url: String, now: Date = Date()) throws -> ContentReply {
        lock.lock(); defer { lock.unlock() }
        let s = try prepare("SELECT payload FROM content WHERE url=?"); defer { sqlite3_finalize(s) }
        bind(url, to: s, at: 1)
        guard sqlite3_step(s) == SQLITE_ROW else { return ContentReply(accountID: accountID, url: url) }
        return try decode(s)
    }
    private func saveUnlocked(_ value: ContentReply) throws {
        guard value.accountID == accountID, value.snapshot == nil || value.snapshot?.url == value.url,
              (value.snapshot?.body.utf8.count ?? 0) <= Self.bodyLimit else { throw LibraryError.invalidEvent }
        let bytes = try JSONEncoder().encode(value)
        let s = try prepare("INSERT OR REPLACE INTO content(url,payload,updated) VALUES(?,?,?)"); defer { sqlite3_finalize(s) }
        bind(value.url, to: s, at: 1)
        _ = bytes.withUnsafeBytes { sqlite3_bind_blob(s, 2, $0.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        sqlite3_bind_double(s, 3, Date().timeIntervalSince1970); try step(s)
    }
    public func save(_ value: ContentReply) throws {
        lock.lock(); defer { lock.unlock() }
        try sql("BEGIN IMMEDIATE")
        do {
            try saveUnlocked(value)
            try sql("COMMIT")
        } catch { try? sql("ROLLBACK"); throw error }
    }
    public func records() throws -> [ContentReply] {
        lock.lock(); defer { lock.unlock() }; return try all()
    }
    /// Reclaim pages after an explicit remove-all operation. Failure does not
    /// restore removed copies; free pages remain available for future saves.
    public func compactAfterRemoval() {
        lock.lock(); defer { lock.unlock() }
        try? sql("PRAGMA wal_checkpoint(TRUNCATE)")
        try? sql("VACUUM")
        try? sql("PRAGMA wal_checkpoint(TRUNCATE)")
    }
    public func metadata(_ key: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        let s = try prepare("SELECT value FROM metadata WHERE key=?"); defer { sqlite3_finalize(s) }
        bind(key, to: s, at: 1)
        return sqlite3_step(s) == SQLITE_ROW ? String(cString: sqlite3_column_text(s, 0)) : nil
    }
    public func setMetadata(_ key: String, value: String) throws {
        lock.lock(); defer { lock.unlock() }
        let s = try prepare("INSERT OR REPLACE INTO metadata(key,value) VALUES(?,?)"); defer { sqlite3_finalize(s) }
        bind(key, to: s, at: 1); bind(value, to: s, at: 2); try step(s)
    }
    /// First open establishes the upgrade baseline. New URL admission and its
    /// queued work commit together, so a storage failure cannot lose the work.
    public func discover(_ urls: [String]) throws -> [String] {
        lock.lock(); defer { lock.unlock() }
        try sql("BEGIN IMMEDIATE")
        do {
            let initialized = try metadata("library-baseline") != nil
            var fresh: [String] = []
            let s = try prepare("INSERT OR IGNORE INTO seen(url) VALUES(?)"); defer { sqlite3_finalize(s) }
            for url in Set(urls) {
                sqlite3_reset(s); sqlite3_clear_bindings(s); bind(url, to: s, at: 1)
                try step(s)
                if initialized && sqlite3_changes(db) == 1 {
                    let value = try read(url: url)
                    if value.snapshot == nil && value.fetch == nil {
                        try saveUnlocked(ContentReply(accountID: accountID, url: url,
                            fetch: ContentFetch(url: url, status: .queued)))
                    }
                    fresh.append(url)
                }
            }
            if !initialized { try setMetadata("library-baseline", value: "1") }
            try sql("COMMIT"); return fresh
        } catch { try? sql("ROLLBACK"); throw error }
    }
    public func summary() throws -> DownloadSummary {
        lock.lock(); defer { lock.unlock() }
        var result = DownloadSummary()
        let s = try prepare("SELECT COALESCE(SUM(CASE WHEN json_extract(payload,'$.snapshot') IS NOT NULL THEN length(payload) ELSE 0 END),0) FROM content")
        if sqlite3_step(s) == SQLITE_ROW { result.bytes = sqlite3_column_int64(s, 0) }
        sqlite3_finalize(s)
        let batch = try metadata("current-batch")
        result.batchCancelled = try metadata("batch-cancelled") == batch && batch != nil
        for value in try all() {
            if value.snapshot != nil { result.saved += 1 }
            switch value.fetch?.status {
            case .queued, .loading: result.queued += 1
            case .failure, .unavailable, .stale: result.failed += 1
            default: break
            }
            if value.fetch?.batchID == batch && batch != nil {
                result.batchTotal += 1
                if value.snapshot != nil { result.batchCompleted += 1 }
            }
        }
        result.storagePaused = try metadata("storage-paused") == "1"
        return result
    }
}

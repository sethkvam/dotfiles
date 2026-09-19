import Foundation
import CSQLite

/// Local-only, disposable cache. Never part of StoreSnapshot, cloud records or ordinary socket replies.
public final class ContentCache: @unchecked Sendable {
    public let accountID: String
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    public static let bodyLimit = 512 * 1024
    public static let byteLimit = 50 * 1024 * 1024
    public static let rowLimit = 200
    public init(url: URL, accountID: String) throws {
        self.accountID = accountID
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }; db = nil; throw LibraryError.storage("cache open")
        }
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            sqlite3_busy_timeout(db, 5000)
            try sql("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; CREATE TABLE IF NOT EXISTS owner (id INTEGER PRIMARY KEY CHECK(id=1), account TEXT NOT NULL); CREATE TABLE IF NOT EXISTS content (url TEXT PRIMARY KEY, payload BLOB NOT NULL, updated REAL NOT NULL)")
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
                // No job survives the owning process. Preserve usable bodies and allow explicit retry.
                for var value in try all() where value.fetch?.status == .loading {
                    value.fetch?.status = value.snapshot == nil ? .failure : .stale
                    value.fetch?.message = "The previous download was interrupted. Retry when ready."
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
        var result = try decode(s)
        if let snapshot = result.snapshot, now.timeIntervalSince(snapshot.fetchedAt) > 7 * 86400, result.fetch?.status == .ready {
            result.fetch?.status = .stale
            result.fetch?.message = "Saved copy is more than a week old. Refresh for updates."
        }
        return result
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
            // Evict oldest records first. The current write is newest; library events remain untouched.
            try sql("DELETE FROM content WHERE url IN (SELECT url FROM content ORDER BY updated DESC LIMIT -1 OFFSET \(Self.rowLimit))")
            while true {
                let s = try prepare("SELECT COALESCE(SUM(length(payload)),0) FROM content")
                let total = sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_int64(s, 0) : 0
                sqlite3_finalize(s)
                if total <= Self.byteLimit { break }
                try sql("DELETE FROM content WHERE url=(SELECT url FROM content ORDER BY updated LIMIT 1)")
            }
            try sql("COMMIT")
        } catch { try? sql("ROLLBACK"); throw error }
    }
}

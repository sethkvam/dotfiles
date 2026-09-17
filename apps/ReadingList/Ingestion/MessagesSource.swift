import Foundation
#if canImport(CSQLite)
import CSQLite
#else
import SQLite3
#endif

public struct SourceConversation: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

/// Transient source data. Never encode this value into the library or cloud.
public struct SourceMessage: Sendable {
    public let id: String
    public let date: Date
    public let isFromMe: Bool
    public let text: String?
    public let attributedBody: Data?
    public let richLinkPayload: Data?
    public init(id: String, date: Date, isFromMe: Bool, text: String? = nil,
                attributedBody: Data? = nil, richLinkPayload: Data? = nil) {
        self.id = id; self.date = date; self.isFromMe = isFromMe; self.text = text
        self.attributedBody = attributedBody; self.richLinkPayload = richLinkPayload
    }
}

public protocol MessagesSource {
    var conversationID: String { get }
    func messages(in interval: DateInterval) throws -> [SourceMessage]
}

public enum MessagesSourceError: Error, LocalizedError {
    case invalidConversation, unavailable, unsupportedSchema, readFailed, missingStableIdentity
    public var errorDescription: String? {
        switch self {
        case .invalidConversation: return "Select a Messages conversation before collecting."
        case .unavailable: return "Messages could not be opened read-only. Check the collector's local access."
        case .unsupportedSchema: return "This Messages database format is not supported."
        case .readFailed: return "Messages could not be read. Saved links remain available."
        case .missingStableIdentity: return "A sent message has no stable source identity. Collection paused to preserve replay safety."
        }
    }
}

/// Opens only the explicit file. Uses the live SQLite/WAL view, never immutable=1.
public struct SQLiteMessagesSource: MessagesSource {
    public let databaseURL: URL
    public let conversationID: String
    public init(databaseURL: URL, conversationID: String) {
        self.databaseURL = databaseURL; self.conversationID = conversationID
    }

    /// Metadata-only query: this picker never joins or reads message bodies.
    public static func conversations(databaseURL: URL) throws -> [SourceConversation] {
        let db = try SourceDatabase(url: databaseURL)
        let columns = try db.columns("chat")
        guard columns.contains("chat_identifier") else { throw MessagesSourceError.unsupportedSchema }
        let title = columns.contains("display_name")
            ? "COALESCE(NULLIF(display_name, ''), chat_identifier)" : "chat_identifier"
        return try db.query("SELECT ROWID, \(title) FROM chat ORDER BY ROWID", bind: { _ in }) { row in
            SourceConversation(id: String(sqlite3_column_int64(row, 0)), title: db.string(row, 1) ?? "Conversation")
        }
    }

    public func messages(in interval: DateInterval) throws -> [SourceMessage] {
        guard let chatID = Int64(conversationID), chatID > 0 else { throw MessagesSourceError.invalidConversation }
        let db = try SourceDatabase(url: databaseURL)
        let columns = try db.columns("message")
        guard Set(["guid", "date", "is_from_me"]).isSubset(of: columns),
              try db.columns("chat_message_join").isSuperset(of: ["chat_id", "message_id"])
        else { throw MessagesSourceError.unsupportedSchema }
        func field(_ name: String) -> String { columns.contains(name) ? "m.\(name)" : "NULL" }
        // Messages has used Apple-epoch seconds and, since High Sierra, nanoseconds.
        let seconds = "(CASE WHEN ABS(m.date) > 1000000000000 THEN m.date / 1000000000.0 ELSE m.date END)"
        let query = """
            SELECT DISTINCT m.ROWID, m.guid, \(seconds), m.is_from_me,
                \(field("text")), \(field("attributedBody")), \(field("payload_data"))
            FROM message m JOIN chat_message_join j ON j.message_id = m.ROWID
            WHERE j.chat_id = ? AND \(seconds) >= ? AND \(seconds) <= ?
            ORDER BY m.date, m.ROWID
            """
        return try db.query(query, bind: { statement in
            sqlite3_bind_int64(statement, 1, chatID)
            sqlite3_bind_double(statement, 2, interval.start.timeIntervalSinceReferenceDate)
            sqlite3_bind_double(statement, 3, interval.end.timeIntervalSinceReferenceDate)
        }) { row in
            let guid = db.string(row, 1)
            if sqlite3_column_int(row, 3) != 0 && (guid?.isEmpty ?? true) {
                throw MessagesSourceError.missingStableIdentity
            }
            return SourceMessage(id: guid.flatMap { $0.isEmpty ? nil : "guid:\($0)" }
                ?? "row:\(sqlite3_column_int64(row, 0))",
                date: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(row, 2)),
                isFromMe: sqlite3_column_int(row, 3) != 0, text: db.string(row, 4),
                attributedBody: db.data(row, 5), richLinkPayload: db.data(row, 6))
        }
    }
}

private final class SourceDatabase {
    private var handle: OpaquePointer?
    init(url: URL) throws {
        guard url.isFileURL, sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              sqlite3_db_readonly(handle, "main") == 1 else {
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw MessagesSourceError.unavailable
        }
        sqlite3_busy_timeout(handle, 2000)
    }
    deinit { if let handle { sqlite3_close(handle) } }
    func columns(_ table: String) throws -> Set<String> {
        Set(try query("PRAGMA table_info(\(table))", bind: { _ in }) { string($0, 1) ?? "" })
    }
    func query<T>(_ sql: String, bind: (OpaquePointer) -> Void, read: (OpaquePointer) throws -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw MessagesSourceError.unsupportedSchema
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_stmt_readonly(statement) == 1 else { throw MessagesSourceError.readFailed }
        bind(statement)
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(try read(statement))
            case SQLITE_DONE: return result
            default: throw MessagesSourceError.readFailed
            }
        }
    }
    func string(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let bytes = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: bytes)
    }
    func data(_ statement: OpaquePointer, _ column: Int32) -> Data? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
        guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}

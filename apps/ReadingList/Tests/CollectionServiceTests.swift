#if os(macOS)
import Foundation
import Testing
import CSQLite
@testable import ReadingCore

@Suite("Collection feedback through the real service — synthetic SQLite only")
struct CollectionServiceTests {
    @Test("Empty, received-only, link-free and historical results are explicit and survive restart")
    func collectionResults() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let service = fixture.service()
        let selected = await service.handle(ServiceRequest(command: "selectConversation", expectedAccountID: "local", conversationID: "1"))
        #expect(selected.error == nil)
        #expect(selected.collectionStatus.contains("No messages"))
        try fixture.insert(id: "received", daysAgo: 1, sent: false, text: "https://example.com/mirror")
        let received = await service.handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(received.collectionStatus.contains("0 sent by you"))
        #expect(received.items.isEmpty)
        try fixture.insert(id: "note", daysAgo: 1, sent: true, text: "Synthetic note without links")
        let noLinks = await service.handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(noLinks.collectionStatus.contains("0 links found"))
        try fixture.insert(id: "historical", daysAgo: 25, sent: true, text: "https://example.com/history")
        let imported = await service.handle(ServiceRequest(command: "import", expectedAccountID: "local"))
        #expect(imported.items.count == 1)
        #expect(imported.collectionStatus.contains("1 new link"))
        #expect(imported.collectionStatus.contains("3 messages"))
        #expect(imported.collectionStatus.contains("2 sent by you"))
        #expect(imported.collectionStatus.contains("since"))
        let reopened = await fixture.service().handle(ServiceRequest(command: "snapshot"))
        #expect(reopened.collectionStatus == imported.collectionStatus)
        let replay = await service.handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(replay.collectionStatus.contains("0 new links"))
        #expect(replay.collectionStatus.contains("1 link found"))
        #expect(replay.items.count == 1)
    }

    @Test("Source failure is returned to the caller, persists through polling and clears on recovery")
    func collectionFailure() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let service = fixture.service()
        _ = await service.handle(ServiceRequest(command: "selectConversation", expectedAccountID: "local", conversationID: "1"))
        try fixture.execute("DROP TABLE message")
        let failed = await service.handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(failed.error == MessagesSourceError.unsupportedSchema.localizedDescription)
        #expect(failed.collectionStatus.contains("Collection failed"))
        let polled = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(polled.collectionStatus == failed.collectionStatus)
        // Persistent collection failure must not masquerade as failure of unrelated reading decisions.
        #expect(polled.error == nil)
        try fixture.createMessages()
        let recovered = await service.handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(recovered.error == nil)
        #expect(recovered.collectionStatus.contains("No messages"))
    }

    @Test("Collect before selecting a conversation returns an actionable error")
    func selectionRequired() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = await fixture.service().handle(ServiceRequest(command: "collect", expectedAccountID: "local"))
        #expect(result.error == MessagesSourceError.invalidConversation.localizedDescription)
    }
}

private struct Fixture {
    let root: URL
    var database: URL { root.appendingPathComponent("source.sqlite") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("collection-service-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try execute("CREATE TABLE chat (chat_identifier TEXT, display_name TEXT); INSERT INTO chat VALUES ('self@example.test', 'Synthetic self'); CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER)")
        try createMessages()
    }
    func service() -> ReadingService {
        ReadingService(options: LaunchOptions(arguments: ["--root", root.path]), sourceDatabaseURL: database, enrichMetadata: false)
    }
    func createMessages() throws {
        try execute("CREATE TABLE message (guid TEXT, date INTEGER, is_from_me INTEGER, text TEXT)")
    }
    func insert(id: String, daysAgo: Int, sent: Bool, text: String) throws {
        let date = Int64(Date().addingTimeInterval(-Double(daysAgo) * 86400).timeIntervalSinceReferenceDate * 1_000_000_000)
        try execute("INSERT INTO message VALUES ('\(id)', \(date), \(sent ? 1 : 0), '\(text)'); INSERT INTO chat_message_join VALUES (1, last_insert_rowid())")
    }
    func execute(_ sql: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open(database.path, &db) == SQLITE_OK else { throw MessagesSourceError.unavailable }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw MessagesSourceError.readFailed }
    }
}
#endif

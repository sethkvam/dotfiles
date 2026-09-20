import Foundation
import Testing
import CSQLite
@testable import ReadingCore

@Suite("Local texts — synthetic messages only")
struct LocalTextTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func splitsPhysicalLinesWithoutChangingWordsOrEmoji() {
        let lines = MessageTextLine.split("  Buy batteries\n\n Book haircut ✂️ \r\n\tKeep this sentence. And this one! 👨‍👩‍👧‍👦\rLast\u{2028}Next\u{2029}End ")
        #expect(lines.map(\.body) == ["Buy batteries", "Book haircut ✂️", "Keep this sentence. And this one! 👨‍👩‍👧‍👦", "Last", "Next", "End"])
        #expect(lines.map(\.position) == [0, 2, 3, 4, 5, 6])
        #expect(MessageTextLine.split("👨‍👩‍👧‍👦").map(\.body) == ["👨‍👩‍👧‍👦"])
        #expect(MessageTextLine.split(" \n\t\r\n").isEmpty)
        #expect(MessageTextLine.split(String(repeating: "A long sentence. ", count: 100)).count == 1)
    }

    @Test func decodedBodyIsUsedOnceAndLinksNeverBecomeTexts() throws {
        let decoder = MessageLinkDecoder()
        let body = "First! 🌿\nSecond?"
        let archive = try NSKeyedArchiver.archivedData(withRootObject: NSAttributedString(string: body), requiringSecureCoding: true)
        for plain in [nil, body] as [String?] {
            let value = decoder.decode(SourceMessage(id: "keyed", date: now, isFromMe: true, text: plain, attributedBody: archive))
            #expect(value.textLines.map(\.body) == ["First! 🌿", "Second?"])
        }
#if os(macOS)
        let legacy = NSArchiver.archivedData(withRootObject: NSAttributedString(string: body))
        #expect(decoder.decode(SourceMessage(id: "legacy", date: now, isFromMe: true, attributedBody: legacy)).textLines.map(\.body) == ["First! 🌿", "Second?"])
#endif
        for text in ["Buy batteries\nhttps://example.com", "mail me@example.com", "Visit www.example.com", "ftp://example.com/file"] {
            #expect(decoder.decode(SourceMessage(id: "link", date: now, isFromMe: true, text: text)).textLines.isEmpty)
        }
        let attributed = NSAttributedString(string: "Friendly label", attributes: [NSAttributedString.Key("NSLink"): URL(string: "https://example.com")!])
        let linkArchive = try NSKeyedArchiver.archivedData(withRootObject: attributed, requiringSecureCoding: true)
        #expect(decoder.decode(SourceMessage(id: "attribute", date: now, isFromMe: true, attributedBody: linkArchive)).textLines.isEmpty)
        let unknown = decoder.decode(SourceMessage(id: "unknown", date: now, isFromMe: true, text: body, attributedBody: Data([1, 2, 3])))
        #expect(unknown.needsRetry && unknown.textLines.isEmpty)
    }

    @Test func backfillReplayResendAndActionsPreserveLinkState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.sqlite")
        let store = try LibraryStore(url: url, accountID: "synthetic")
        let source = TextSource(rows: [
            message("original", " Buy batteries\n\nBook haircut ", offset: -60),
            message("resend", "Buy batteries\n\nBook haircut", offset: -30),
            message("mirror", "Buy batteries", offset: -20, sent: false),
            message("old", "Outside admitted window", offset: -30 * 86400),
            message("link", "Comment\nhttps://example.com", offset: -90)
        ])
        let link = ReadingEvent(id: "saved-link", url: "https://example.com", kind: .occurrence, occurrenceID: "saved-occurrence", occurredAt: now)
        try store.merge([link], enqueue: true)
        _ = try store.decide(url: link.url, occurrenceID: link.occurrenceID, state: .read, requestID: "saved-read")
        _ = try store.setCategory(id: "category", name: "Synthetic", requestID: "saved-category")
        _ = try store.assignCategory(url: link.url, categoryID: "category", assigned: true, requestID: "saved-assignment")
        let prefix = "collector." + OpaqueIdentity.hash(source.conversationID) + "."
        try store.transaction {
            $0.local[prefix + "floor"] = String(now.addingTimeInterval(-14 * 86400).timeIntervalSince1970)
            $0.local[prefix + "checkpoint"] = String(now.timeIntervalSince1970)
            $0.local[prefix + "receipt.previously-skipped"] = "v1:synthetic:decoded"
            $0.cloudToken = Data([1, 2, 3])
        }
        let before = try store.snapshot()
        let pipeline = CollectorPipeline(source: source, store: store)
        #expect(try pipeline.collect(now: now).newTexts == 4)
        let first = try store.snapshot()
        let items = try #require(first.localTexts?.items)
        #expect(items.map(\.textBody) == ["Buy batteries", "Book haircut", "Buy batteries", "Book haircut"])
        #expect(items[0].latestDate > items[2].latestDate)
        #expect(Set(items.map(\.id)).count == 4)
        let read = try store.decideText(id: items[0].id, state: .read, requestID: "text-read")
        #expect(try store.decideText(id: items[0].id, state: .read, requestID: "text-read") == read)
        _ = try store.decideText(id: items[1].id, state: .dismissed, requestID: "text-dismiss")
        #expect(try store.snapshot().localTexts?.items.map(\.state) == [.read, .dismissed, .unread, .unread])
        _ = try store.undoText(eventID: read, requestID: "undo-read")
        let restore = try store.decideText(id: items[1].id, state: .unread, requestID: "restore")
        _ = try store.undoText(eventID: restore)
        #expect(try store.snapshot().localTexts?.items.map(\.state) == [.unread, .dismissed, .unread, .unread])
        #expect(try pipeline.collect(now: now).newTexts == 0)
        let after = try store.snapshot()
        #expect(after.localTexts?.records == first.localTexts?.records)
        #expect(after.events == first.events && after.pendingEventIDs == first.pendingEventIDs)
        #expect(after.cloudToken == before.cloudToken)
        #expect(LibraryProjection.items(events: after.events).first?.state == .read)
        #expect(CategoryProjection.categories(events: after.events) == CategoryProjection.categories(events: before.events))
        #expect(CategoryProjection.assignments(events: after.events) == CategoryProjection.assignments(events: before.events))
        #expect(try LibraryStore(url: url, accountID: "synthetic").snapshot() == after)
        let cloudBytes = String(decoding: try JSONEncoder().encode(after.events), as: UTF8.self)
        #expect(!cloudBytes.contains("Buy batteries") && !cloudBytes.contains("local-text:"))
        #expect(try pipeline.importPreviousMonth(now: now).newTexts == 1)
        let fresh = try LibraryStore(url: directory.appendingPathComponent("fresh.sqlite"), accountID: "synthetic")
        _ = try CollectorPipeline(source: source, store: fresh).collect(now: now)
        #expect(try fresh.snapshot().localTexts?.records == first.localTexts?.records)
    }

    @Test func populatedVersionTwoMigratesWithoutChangingOutboxOrDecisions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.sqlite")
        var old = StoreSnapshot(accountID: "synthetic", deviceID: "existing-device")
        old.version = 2; old.clock = 17; old.cloudToken = Data([9, 8, 7])
        old.events = [ReadingEvent(id: "link", url: "https://example.com", kind: .occurrence, occurrenceID: "source", occurredAt: now)]
        old.pendingEventIDs = ["link"]; old.local = ["selectedConversation": "1", "collector.old-receipt": "decoded"]
        let bytes = try JSONEncoder().encode(old)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        #expect(sqlite3_exec(db, "CREATE TABLE library (id INTEGER PRIMARY KEY, payload BLOB); INSERT INTO library VALUES(1,X'\(hex)')", nil, nil, nil) == SQLITE_OK)
        let store = try LibraryStore(url: url, accountID: "synthetic")
        var expected = old; expected.version = 3
        #expect(try store.snapshot() == expected)
    }

    @Test func zoneRecoveryUploadsOnlyExistingLinkEvents() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LibraryStore(url: directory.appendingPathComponent("library.sqlite"), accountID: "synthetic")
        try store.merge([ReadingEvent(id: "link", url: "https://example.com", kind: .occurrence, occurrenceID: "link", occurredAt: now)], enqueue: false)
        _ = try CollectorPipeline(source: TextSource(rows: [message("text", "Synthetic local-only line", offset: -1)]), store: store).collect(now: now)
        let item = try #require(store.snapshot().localTexts?.items.first)
        _ = try store.decideText(id: item.id, state: .dismissed)
        try store.saveNotes("Synthetic link note", for: "https://example.com", replacing: "")
        try store.saveNotes("Synthetic text note", for: item.id, replacing: "")
        let local = try store.snapshot().localTexts
        let transport = TextBoundaryTransport()
        let status = await SyncCoordinator(store: store, transport: transport).run()
        #expect(status.phase == "synced")
        #expect(await transport.uploaded.map(\.id) == ["link"])
        #expect(try store.snapshot().localTexts == local)
        #expect(try store.notes(for: item.id) == "Synthetic text note")
        #expect(try store.notes(for: "https://example.com") == "Synthetic link note")
        let wire = try JSONEncoder().encode(await transport.uploaded)
        #expect(!String(decoding: wire, as: UTF8.self).contains("Synthetic link note"))
        #expect(!String(decoding: wire, as: UTF8.self).contains("Synthetic text note"))
        #expect(try store.snapshot().pendingEventIDs.isEmpty)
    }

    private func message(_ id: String, _ text: String, offset: TimeInterval, sent: Bool = true) -> SourceMessage {
        SourceMessage(id: id, date: now.addingTimeInterval(offset), isFromMe: sent, text: text)
    }
}
private struct TextSource: MessagesSource {
    let conversationID = "synthetic-selected"
    var rows: [SourceMessage]
    func messages(in interval: DateInterval) throws -> [SourceMessage] {
        rows.filter { interval.contains($0.date) }
    }
}

private actor TextBoundaryTransport: CloudTransport {
    var uploaded: [ReadingEvent] = []
    var missingZone = true
    func accountState() async throws -> CloudAccountState { .available("synthetic") }
    func prepare(accountID: String) async throws {
        if missingZone { missingZone = false; throw CloudSyncError.zoneMissing }
    }
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult {
        uploaded += events
        return CloudUploadResult(acknowledged: Set(events.map(\.id)))
    }
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage {
        CloudPage(events: [], token: Data([1]))
    }
}

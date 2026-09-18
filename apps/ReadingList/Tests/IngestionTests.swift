import Foundation
import LinkPresentation
import Testing
import ReadingCore
#if canImport(CSQLite)
import CSQLite
#else
import SQLite3
#endif

@Suite("Selected conversation collection — synthetic sources only")
struct IngestionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Native plain, keyed, typedstream and rich-link decoders preserve multiple exact URLs")
    func extraction() throws {
        let a = "https://example.com/a?x=1&y=2"
        let b = "https://example.org/B#part"
        let body = NSAttributedString(string: "NSAttribute is legitimate text. " + String(repeating: "Unicode note 🌿 ", count: 200) + "Read \(a) and \(b)")
        let keyed = try NSKeyedArchiver.archivedData(withRootObject: body, requiringSecureCoding: true)
        let metadata = LPLinkMetadata()
        metadata.originalURL = URL(string: "https://original.example/path?source=sent")
        metadata.url = URL(string: "https://redirect.example/")
        let rich = try NSKeyedArchiver.archivedData(withRootObject: metadata, requiringSecureCoding: true)
        let decoder = MessageLinkDecoder()
        let keyedResult = decoder.decode(SourceMessage(id: "keyed", date: now, isFromMe: true,
            text: "\(a)", attributedBody: keyed, richLinkPayload: rich))
        #expect(keyedResult.urls == [a, b, "https://original.example/path?source=sent"])
        #expect(!keyedResult.needsRetry)
        #if os(macOS)
        let legacy = NSArchiver.archivedData(withRootObject: body)
        let legacyResult = decoder.decode(SourceMessage(id: "typed", date: now, isFromMe: true, attributedBody: legacy))
        #expect(legacyResult.urls == [a, b])
        #expect(!legacyResult.needsRetry)
        #endif
        #expect(MessageLinkDecoder.extractURLs("ftp://excluded.example https://kept.example/a, www.bare.example") == ["https://kept.example/a"])
    }

    @Test("Link attributes decode, malformed archives retry without blocking plain links")
    func malformedAndAttributes() throws {
        let attributed = NSAttributedString(string: "Read this", attributes: [NSAttributedString.Key("NSLink"): URL(string: "https://attribute.example/")!])
        let bytes = try NSKeyedArchiver.archivedData(withRootObject: attributed, requiringSecureCoding: true)
        let result = MessageLinkDecoder().decode(SourceMessage(id: "a", date: now, isFromMe: true, attributedBody: bytes))
        #expect(result.urls == ["https://attribute.example/"])
        #if os(macOS)
        let legacy = NSArchiver.archivedData(withRootObject: attributed)
        #expect(MessageLinkDecoder().decode(SourceMessage(id: "legacy-link", date: now, isFromMe: true, attributedBody: legacy)).urls == ["https://attribute.example/"])
        #endif
        let bad = MessageLinkDecoder().decode(SourceMessage(id: "b", date: now, isFromMe: true,
            text: "https://plain.example/", attributedBody: Data([4, 11] + Array("streamtyped".utf8) + [0]),
            richLinkPayload: Data("not an archive".utf8)))
        #expect(bad.urls == ["https://plain.example/"])
        #expect(bad.needsRetry)
        let tooLarge = MessageLinkDecoder().decode(SourceMessage(id: "large", date: now, isFromMe: true,
            attributedBody: Data(repeating: 0, count: 2 * 1024 * 1024 + 1)))
        #expect(tooLarge.needsRetry)
    }

    @Test("Real SQLite adapter confines reads to the selected chat and leaves its source unchanged")
    func sqliteAdapter() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("fixture.sqlite")
        try createFixtureDatabase(at: url, now: now)
        let before = try Data(contentsOf: url)
        let choices = try SQLiteMessagesSource.conversations(databaseURL: url)
        #expect(choices == [SourceConversation(id: "1", title: "Synthetic self"), SourceConversation(id: "2", title: "Other synthetic chat")])
        let source = SQLiteMessagesSource(databaseURL: url, conversationID: "1")
        let rows = try source.messages(in: DateInterval(start: now.addingTimeInterval(-60), end: now))
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(row.id == "guid:selected-guid")
        #expect(row.text == "https://selected.example/")
        #expect(row.date.timeIntervalSince1970 == now.timeIntervalSince1970 - 10)
        #expect(row.isFromMe)
        #expect(MessageLinkDecoder().decode(row).urls == ["https://selected.example/", "https://encoded.example/", "https://rich.example/"])
        #expect(try Data(contentsOf: url) == before)
        #expect(throws: MessagesSourceError.self) {
            try SQLiteMessagesSource(databaseURL: url, conversationID: "1 OR 1=1").messages(in: DateInterval(start: now, duration: 1))
        }
        var fixtureWriter: OpaquePointer?
        #expect(sqlite3_open(url.path, &fixtureWriter) == SQLITE_OK)
        defer { sqlite3_close(fixtureWriter) }
        #expect(sqlite3_exec(fixtureWriter, "UPDATE message SET guid = NULL WHERE ROWID = 1", nil, nil, nil) == SQLITE_OK)
        #expect(throws: MessagesSourceError.self) {
            try source.messages(in: DateInterval(start: now.addingTimeInterval(-60), end: now))
        }
    }

    @Test("Replay and restart preserve a decision; received mirrors never create intent")
    func replayAndMirrors() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("library.sqlite")
        let store = try LibraryStore(url: file, accountID: "fixture")
        let source = FixtureMessagesSource(rows: [message("received", offset: -29, sent: false)])
        let pipeline = CollectorPipeline(source: source, store: store)
        #expect(try pipeline.collect(now: now).newOccurrences == 0)
        source.rows.append(message("sent", offset: -30))
        #expect(try pipeline.collect(now: now).newOccurrences == 1)
        let item = try #require(LibraryProjection.items(events: store.snapshot().events).first)
        _ = try store.decide(url: item.url, occurrenceID: item.occurrenceID, state: .read)
        #expect(try pipeline.collect(now: now).newOccurrences == 0)
        let restarted = try LibraryStore(url: file, accountID: "fixture")
        #expect(try CollectorPipeline(source: source, store: restarted).collect(now: now).newOccurrences == 0)
        #expect(try LibraryProjection.items(events: restarted.snapshot().events).first?.state == .read)
        source.rows.append(message("second-sent", offset: -29))
        #expect(try pipeline.collect(now: now).newOccurrences == 1)
        #expect(try LibraryProjection.items(events: store.snapshot().events).first?.state == .unread)
        source.rows.append(message("same-timestamp-separate-send", offset: -29))
        #expect(try pipeline.collect(now: now).newOccurrences == 1)
        #expect(try store.snapshot().events.filter { $0.kind == .occurrence }.count == 3)
    }

    @Test("Fixed admission floor reconciles late rows and historical imports preserve latest decisions")
    func historyAndLateArrival() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LibraryStore(url: directory.appendingPathComponent("library.sqlite"), accountID: "fixture")
        let source = FixtureMessagesSource(rows: [message("current", offset: -20)])
        let pipeline = CollectorPipeline(source: source, store: store)
        let first = try pipeline.collect(now: now)
        let item = try #require(LibraryProjection.items(events: store.snapshot().events).first)
        _ = try store.decide(url: item.url, occurrenceID: item.occurrenceID, state: .dismissed)
        source.rows += [message("late", offset: -7 * 86400, url: "https://late.example/"), message("old", offset: -20 * 86400)]
        let second = try pipeline.collect(now: now.addingTimeInterval(3 * 86400))
        #expect(second.floor == first.floor)
        #expect(second.newOccurrences == 1)
        #expect(try pipeline.importPreviousMonth(now: now).newOccurrences == 1)
        #expect(try LibraryProjection.items(events: store.snapshot().events).first { $0.url == item.url }?.state == .dismissed)
        #expect(try pipeline.collect(now: now).newOccurrences == 0)
    }

    @Test("Changed and initially undecodable bodies retry without manufacturing resends or persisting notes")
    func changedBodyRetry() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LibraryStore(url: directory.appendingPathComponent("library.sqlite"), accountID: "fixture")
        let privateNote = "PRIVATE SYNTHETIC NOTE MUST NOT PERSIST"
        let source = FixtureMessagesSource(rows: [SourceMessage(id: "same-guid", date: now, isFromMe: true,
            text: privateNote + " https://first.example/", attributedBody: Data("unknown".utf8))])
        let pipeline = CollectorPipeline(source: source, store: store)
        #expect(try pipeline.collect(now: now).pendingDecodes == 1)
        #expect(try pipeline.collect(now: now).pendingDecodes == 1)
        let item = try #require(LibraryProjection.items(events: store.snapshot().events).first)
        _ = try store.decide(url: item.url, occurrenceID: item.occurrenceID, state: .read)
        let encoded = try NSKeyedArchiver.archivedData(withRootObject: NSAttributedString(string: "https://second.example/"), requiringSecureCoding: true)
        source.rows = [SourceMessage(id: "same-guid", date: now, isFromMe: true, text: privateNote + " https://first.example/", attributedBody: encoded)]
        let repaired = try pipeline.collect(now: now)
        #expect(repaired.newOccurrences == 1)
        #expect(repaired.pendingDecodes == 0)
        let state = try store.snapshot()
        #expect(LibraryProjection.items(events: state.events).first { $0.url == item.url }?.state == .read)
        #expect(Set(state.events.filter { $0.kind == .occurrence }.map(\.occurrenceID)).count == 1)
        let persisted = String(data: try JSONEncoder().encode(state), encoding: .utf8)!
        #expect(!persisted.contains(privateNote))
        #expect(!persisted.contains("same-guid"))
    }

    @Test("A failed source scan does not advance admission; committed receipts/events/outbox replay together")
    func failedScanAndAtomicReplay() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LibraryStore(url: directory.appendingPathComponent("library.sqlite"), accountID: "fixture")
        let source = FixtureMessagesSource(rows: [message("one", offset: -1), message("two", offset: -1, url: "https://second.example/")])
        let pipeline = CollectorPipeline(source: source, store: store)
        let initial = try store.snapshot()
        source.shouldFail = true
        #expect(throws: MessagesSourceError.self) { try pipeline.collect(now: now) }
        #expect(try store.snapshot() == initial)
        source.shouldFail = false
        #expect(try pipeline.collect(now: now).newOccurrences == 2)
        let committed = try store.snapshot()
        #expect(committed.pendingEventIDs.count == 2)
        #expect(committed.local.keys.filter { $0.contains(".receipt.") }.count == 2)
        #expect(committed.local.keys.contains { $0.hasSuffix(".checkpoint") })
        #expect(try pipeline.collect(now: now).newOccurrences == 0)
        let replayed = try store.snapshot()
        var expectedReplay = committed
        // Replaying changes only the visible count of newly added links.
        expectedReplay.local["collection.status"] = replayed.local["collection.status"]
        #expect(replayed == expectedReplay)
        #expect(replayed.local["collection.status"]?.contains("0 new links") == true)
        // Store rollback also includes ingestion bookkeeping and pending work.
        #expect(throws: MessagesSourceError.self) {
            try store.transaction { snapshot in
                snapshot.local["collector.failed-checkpoint"] = "bad"
                snapshot.events.removeAll()
                snapshot.pendingEventIDs.removeAll()
                throw MessagesSourceError.readFailed
            }
        }
        #expect(try store.snapshot() == replayed)
    }

    @Test("Fresh installations and migrated chat IDs reproduce account-scoped source events and preserve cloud decisions")
    func freshStoreReplayIdentity() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func makeStore(_ name: String, account: String = "opaque-stable-account") throws -> LibraryStore {
            try LibraryStore(url: directory.appendingPathComponent(name + ".sqlite"), accountID: account)
        }
        let source = FixtureMessagesSource(rows: [SourceMessage(id: "guid:stable-source", date: now.addingTimeInterval(-1.123456), isFromMe: true, text: "https://restored.example/")])
        let first = try makeStore("first")
        #expect(try CollectorPipeline(source: source, store: first).collect(now: now).newOccurrences == 1)
        let original = try #require(first.snapshot().events.first)
        _ = try first.decide(url: original.url, occurrenceID: original.occurrenceID, state: .read)

        // A new store has a different device ID and local receipt salt. A
        // migrated Messages database can also assign a different chat ROWID.
        let fresh = try makeStore("fresh")
        let migratedSource = FixtureMessagesSource(rows: source.rows, conversationID: "migrated-chat-row")
        #expect(try CollectorPipeline(source: migratedSource, store: fresh).collect(now: now).newOccurrences == 1)
        #expect(try fresh.snapshot().events == [original])
        #expect(try fresh.snapshot().deviceID != first.snapshot().deviceID)
        try fresh.merge(first.snapshot().events, enqueue: false)
        #expect(try LibraryProjection.items(events: fresh.snapshot().events).first?.state == .read)

        // Restore cloud records before the first source scan: no new occurrence
        // and no pending upload may be manufactured by the local reinstall.
        let restored = try makeStore("restored")
        try restored.merge(first.snapshot().events, enqueue: false)
        #expect(try CollectorPipeline(source: migratedSource, store: restored).collect(now: now).newOccurrences == 0)
        #expect(try restored.snapshot().pendingEventIDs.isEmpty)
        #expect(try LibraryProjection.items(events: restored.snapshot().events).first?.state == .read)

        let otherAccount = try makeStore("other-account", account: "other-opaque-account")
        #expect(try CollectorPipeline(source: source, store: otherAccount).collect(now: now).newOccurrences == 1)
        #expect(try otherAccount.snapshot().events.first?.occurrenceID != original.occurrenceID)
        #expect(original.clock == 0)
        #expect(original.deviceID == "messages-collector-v1")
        #expect(abs(original.occurredAt.timeIntervalSince1970 - source.rows[0].date.timeIntervalSince1970) < 0.0005)
    }

    #if os(macOS)
    @Test("Legacy parsing bounds malformed sizes, depth and truncation without instantiating archive classes")
    func boundedLegacyParser() throws {
        let header = [UInt8]([4, 11] + Array("streamtyped".utf8) + [0x81, 0xe8, 0x03])
        let overflowType = Array(("[" + String(repeating: "9", count: 40) + "c]").utf8)
        let oversized = Data(header + [0x84, UInt8(overflowType.count)] + overflowType)
        #expect(throws: TypedStreamDecoderError.self) { try TypedStreamDecoder.decode(oversized) }
        let deepClasses = Data(header + [0x84, 1, 0x40] + Array(repeating: [UInt8](arrayLiteral: 0x84, 0x84, 1, 65, 0), count: 256).flatMap { $0 } + [0x85])
        #expect(throws: TypedStreamDecoderError.self) { try TypedStreamDecoder.decode(deepClasses) }
        let deepIntegers = Data(header + [0x84, 1, 0x69] + Array(repeating: UInt8(0xff), count: 256) + [1, 0x86])
        #expect(throws: TypedStreamDecoderError.self) { try TypedStreamDecoder.decode(deepIntegers) }

        let archive = NSArchiver.archivedData(withRootObject: NSAttributedString(string: "https://bounded.example/NSPath"))
        var rejected = 0
        for count in 0..<archive.count {
            let result = MessageLinkDecoder().decode(SourceMessage(id: "truncated", date: now, isFromMe: true, attributedBody: archive.prefix(count)))
            if result.needsRetry { rejected += 1 }
            #expect(result.urls.allSatisfy { $0 == "https://bounded.example/NSPath" })
        }
        #expect(rejected > archive.count / 2)
        // Deterministic bounded mutation corpus catches Swift traps as test
        // process failures while ordinary unsupported data returns a retry.
        for index in archive.indices {
            for byte: UInt8 in [0, 0x81, 0x82, 0x84, 0xff] {
                var mutated = archive
                mutated[index] = byte
                _ = MessageLinkDecoder().decode(SourceMessage(id: "mutated", date: now, isFromMe: true, attributedBody: mutated))
            }
        }
        let foreignRoot = NSArchiver.archivedData(withRootObject: "https://foreign-root.example/" as NSString)
        let foreign = MessageLinkDecoder().decode(SourceMessage(id: "foreign", date: now, isFromMe: true, attributedBody: foreignRoot))
        #expect(foreign.needsRetry)
        #expect(foreign.urls.isEmpty)
    }
    #endif

    private func message(_ id: String, offset: TimeInterval, sent: Bool = true, url: String = "https://example.com/read") -> SourceMessage {
        SourceMessage(id: id, date: now.addingTimeInterval(offset), isFromMe: sent, text: url)
    }
}

private final class FixtureMessagesSource: MessagesSource {
    let conversationID: String
    var rows: [SourceMessage]
    var shouldFail = false
    init(rows: [SourceMessage], conversationID: String = "synthetic-conversation") {
        self.rows = rows; self.conversationID = conversationID
    }
    func messages(in interval: DateInterval) throws -> [SourceMessage] {
        if shouldFail { throw MessagesSourceError.readFailed }
        return rows.filter { $0.date >= interval.start && $0.date <= interval.end }
    }
}

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("reading-ingestion-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func createFixtureDatabase(at url: URL, now: Date) throws {
    var db: OpaquePointer?
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw MessagesSourceError.unavailable }
    defer { sqlite3_close(db) }
    let selectedDate = Int64((now.timeIntervalSinceReferenceDate - 10) * 1_000_000_000)
    let oldDate = Int64((now.timeIntervalSinceReferenceDate - 1000) * 1_000_000_000)
    let attributed = try NSKeyedArchiver.archivedData(withRootObject: NSAttributedString(string: "https://encoded.example/"), requiringSecureCoding: true)
    let metadata = LPLinkMetadata()
    metadata.originalURL = URL(string: "https://rich.example/")
    let rich = try NSKeyedArchiver.archivedData(withRootObject: metadata, requiringSecureCoding: true)
    let attributedHex = attributed.map { String(format: "%02x", $0) }.joined()
    let richHex = rich.map { String(format: "%02x", $0) }.joined()
    let sql = """
        CREATE TABLE chat (chat_identifier TEXT, display_name TEXT);
        CREATE TABLE message (guid TEXT, date INTEGER, is_from_me INTEGER, text TEXT, attributedBody BLOB, payload_data BLOB);
        CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
        INSERT INTO chat VALUES ('self@example.test', 'Synthetic self'), ('other@example.test', 'Other synthetic chat');
        INSERT INTO message VALUES ('selected-guid', \(selectedDate), 1, 'https://selected.example/', X'\(attributedHex)', X'\(richHex)');
        INSERT INTO message VALUES ('other-guid', \(selectedDate), 1, 'PRIVATE OTHER CHAT https://other.example/', NULL, NULL);
        INSERT INTO message VALUES ('outside-range', \(oldDate), 1, 'https://outside.example/', NULL, NULL);
        INSERT INTO chat_message_join VALUES (1,1), (2,2), (1,3), (1,1);
        """
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw MessagesSourceError.readFailed }
}

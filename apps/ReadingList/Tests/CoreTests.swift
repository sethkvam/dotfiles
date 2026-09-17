import Foundation
import Testing
@testable import ReadingCore

private func store() throws -> LibraryStore {
    try LibraryStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("library.sqlite"), accountID: "fixture")
}
private func occurrence(_ id: String, date: Double = 1, url: String = "https://example.com/read?a=1#part") -> ReadingEvent {
    ReadingEvent(id: id, url: url, kind: .occurrence, occurrenceID: id, occurredAt: Date(timeIntervalSince1970: date))
}
@Test func cloudProvisioningFixtureReplaysWithoutChangingIntent() throws {
    let db = try store()
    try DemoLibrary.seedCloudVerification(db)
    let item = try #require(LibraryProjection.items(events: db.snapshot().events).first)
    #expect(try db.snapshot().pendingEventIDs.contains(item.occurrenceID))
    _ = try db.decide(url: item.url, occurrenceID: item.occurrenceID, state: .read)
    try DemoLibrary.seedCloudVerification(db)
    #expect(try db.snapshot().events.count == 2)
    #expect(LibraryProjection.items(events: try db.snapshot().events).first?.state == .read)
    let second = try store()
    try DemoLibrary.seedCloudVerification(second)
    #expect(try second.snapshot().events.first == db.snapshot().events.first)
}
@Test func exactURLsReplayResendAndHistoricalImport() throws {
    let db = try store(), first = occurrence("first")
    try db.merge([first], enqueue: true)
    _ = try db.decide(url: first.url, occurrenceID: first.id, state: .read)
    try db.merge([first, occurrence("old", date: 0)], enqueue: true)
    #expect(LibraryProjection.items(events: try db.snapshot().events).first?.state == .read)
    try db.merge([occurrence("new", date: 2), occurrence("different", date: 3, url: "https://example.com/read?a=2#part")], enqueue: true)
    let items = LibraryProjection.items(events: try db.snapshot().events)
    #expect(items.count == 2)
    #expect(items.allSatisfy { $0.state == .unread })
    #expect(items.last?.occurrenceID == "new")
}
@Test(arguments: [true, false]) func offlineDecisionCannotClearNewerOccurrence(newFirst: Bool) throws {
    let db = try store(), old = occurrence("old"), new = occurrence("new", date: 2)
    try db.merge([old], enqueue: false)
    let delayed = ReadingEvent(id: "phone-read", url: old.url, kind: .decision, occurrenceID: old.id,
                               occurredAt: Date(), clock: 500, deviceID: "phone", state: .read)
    try db.merge(newFirst ? [new, delayed] : [delayed, new], enqueue: false)
    #expect(LibraryProjection.items(events: try db.snapshot().events).first?.state == .unread)
}
@Test(arguments: [true, false]) func concurrentDecisionAndUndoConverge(reverse: Bool) throws {
    let first = occurrence("first")
    let a = ReadingEvent(id: "a", url: first.url, kind: .decision, occurrenceID: first.id, occurredAt: Date(timeIntervalSince1970: 2), clock: 1, deviceID: "A", state: .read)
    let b = ReadingEvent(id: "b", url: first.url, kind: .decision, occurrenceID: first.id, occurredAt: Date(timeIntervalSince1970: 2), clock: 1, deviceID: "B", state: .dismissed)
    let undo = ReadingEvent(id: "undo-b", url: first.url, kind: .undo, occurrenceID: first.id, occurredAt: Date(timeIntervalSince1970: 3), clock: 2, deviceID: "B", targetEventID: "b")
    let db = try store()
    try db.merge(reverse ? [b, a, first] : [first, a, b], enqueue: false)
    #expect(LibraryProjection.items(events: try db.snapshot().events).first?.state == .dismissed)
    let other = try store()
    try other.merge(reverse ? [undo, b, a, first] : [first, a, b, undo], enqueue: false)
    #expect(LibraryProjection.items(events: try other.snapshot().events).first?.state == .read)
}
@Test func persistenceOutboxRollbackAndAccountIsolation() throws {
    let db = try store(), item = occurrence("first")
    try db.merge([item], enqueue: true)
    let decision = try db.decide(url: item.url, occurrenceID: item.id, state: .dismissed, requestID: "stable-request")
    #expect(try db.decide(url: item.url, occurrenceID: item.id, state: .dismissed, requestID: "stable-request") == decision)
    let before = try db.snapshot()
    #expect(throws: LibraryError.self) {
        try db.transaction { snapshot in
            snapshot.local["checkpoint"] = "later"
            try snapshot.insert(occurrence("uncommitted", date: 3), enqueue: true)
            throw LibraryError.storage("fixture interruption")
        }
    }
    let reopened = try LibraryStore(url: db.url, accountID: "fixture")
    #expect(try reopened.snapshot() == before)
    #expect(try reopened.snapshot().pendingEventIDs.contains("stable-request"))
    #expect(throws: LibraryError.self) { try LibraryStore(url: db.url, accountID: "another") }
    _ = try reopened.undo(eventID: decision.id)
    #expect(LibraryProjection.items(events: try reopened.snapshot().events).first?.state == .unread)
}
@Test func undoOldDecisionAndMetadataCannotClearResend() throws {
    let db = try store(), first = occurrence("first")
    try db.merge([first], enqueue: true)
    let read = try db.decide(url: first.url, occurrenceID: first.id, state: .read)
    try db.merge([occurrence("new", date: 2)], enqueue: false)
    _ = try db.undo(eventID: read.id)
    try db.merge([ReadingEvent(id: "title", url: first.url, kind: .metadata, occurrenceID: first.id, occurredAt: Date(), clock: 100, deviceID: "title", title: "Saved first")], enqueue: true)
    let item = try #require(LibraryProjection.items(events: db.snapshot().events).first)
    #expect(item.state == .unread)
    #expect(item.occurrenceID == "new")
    #expect(item.title == "Saved first")
}
@Test func identityCollisionRejectsWholeBatch() throws {
    let db = try store(), item = occurrence("first")
    try db.merge([item], enqueue: false)
    var conflicting = item; conflicting.url = "https://example.org/other"
    #expect(throws: LibraryError.self) { try db.merge([occurrence("second"), conflicting], enqueue: false) }
    #expect(try db.snapshot().events == [item])
}

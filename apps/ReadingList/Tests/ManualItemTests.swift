import Foundation
import Testing
@testable import ReadingCore

@Suite("Manual items and notes — synthetic only")
struct ManualItemTests {
    private func store(_ root: URL) throws -> LibraryStore {
        try LibraryStore(url: root.appendingPathComponent("library.sqlite3"), accountID: "demo")
    }
    @Test func manualTextIsOneItemAndReplaysPreserveEditsAndDecisions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try store(root)
        let request = UUID().uuidString
        let body = "  Synthetic first paragraph. 🌿\n\nSecond paragraph stays together.  "
        let notes = String(repeating: "Synthetic long-form note.\n\n", count: 400)
        let id = try store.createItem(url: nil, text: body, notes: notes, requestID: request)
        #expect(try store.snapshot().localTexts?.records.count == 1)
        #expect(try store.snapshot().localTexts?.records.first?.body == body)
        try store.saveNotes("Revised\n\nnotes ✂️", for: id, replacing: notes)
        _ = try store.decideText(id: id, state: .dismissed)
        #expect(try store.createItem(url: nil, text: body, notes: notes, requestID: request) == id)
        #expect(try store.notes(for: id) == "Revised\n\nnotes ✂️")
        #expect(try store.snapshot().localTexts?.items.first?.state == .dismissed)
        #expect(throws: LibraryError.self) {
            try store.createItem(url: nil, text: "Different", notes: "", requestID: request)
        }
        #expect(throws: LibraryError.self) {
            try store.createItem(url: "https://example.com", text: nil, notes: "", requestID: request)
        }
        let next = try store.createItem(url: nil, text: body, notes: "", requestID: UUID().uuidString)
        #expect(next != id)
        #expect(try store.snapshot().localTexts?.records.count == 2)
        #expect(try store.snapshot().events.isEmpty)
        #expect(try store.snapshot().pendingEventIDs.isEmpty)
        let reopened = try self.store(root)
        #expect(try reopened.notes(for: id) == "Revised\n\nnotes ✂️")
        #expect(try reopened.snapshot().localTexts == store.snapshot().localTexts)
    }

    @Test func linksUseExistingOccurrencesWhileNotesRemainLocalAndRecoverable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try store(root)
        let first = UUID().uuidString
        let url = try store.createItem(url: " https://example.com/manual ", text: nil, notes: "Synthetic private notes", requestID: first, now: Date(timeIntervalSince1970: 100))
        let decision = try store.decide(url: url, occurrenceID: first, state: .read)
        _ = try store.createItem(url: url, text: nil, notes: "old creation draft", requestID: first)
        #expect(try LibraryProjection.items(events: store.snapshot().events).first?.state == .read)
        #expect(try store.notes(for: url) == "Synthetic private notes")
        _ = try store.createItem(url: url, text: nil, notes: "", requestID: UUID().uuidString, now: Date(timeIntervalSince1970: 200))
        #expect(try LibraryProjection.items(events: store.snapshot().events).first?.state == .unread)
        #expect(try store.notes(for: url) == "Synthetic private notes")
        #expect(try store.snapshot().events.contains(decision))
        let events = try JSONEncoder().encode(store.snapshot().events)
        #expect(!String(decoding: events, as: UTF8.self).contains("Synthetic private notes"))
        #expect(try store.snapshot().pendingEventIDs.count == 3)
        _ = try store.createItem(url: url, text: nil, notes: "Additional notes", requestID: UUID().uuidString)
        #expect(try store.notes(for: url) == "Synthetic private notes\n\nAdditional notes")
        let before = try store.snapshot()
        #expect(throws: LibraryError.self) {
            try store.createItem(url: "file:///tmp/synthetic", text: nil, notes: "Must not save", requestID: UUID().uuidString)
        }
        #expect(try store.snapshot() == before)
    }

    @Test func notesSaveReplayConflictClearAndMissingItem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try store(root)
        let id = try store.createItem(url: nil, text: "Synthetic item", notes: "", requestID: UUID().uuidString)
        try store.saveNotes("First\n\nSecond", for: id, replacing: "")
        try store.saveNotes("First\n\nSecond", for: id, replacing: "") // uncertain-save replay
        #expect(throws: LibraryError.self) { try store.saveNotes("Old editor", for: id, replacing: "") }
        #expect(try store.notes(for: id) == "First\n\nSecond")
        try store.saveNotes("", for: id, replacing: "First\n\nSecond")
        #expect(try store.notes(for: id).isEmpty)
        #expect(throws: LibraryError.self) { try store.saveNotes("Orphan", for: "missing", replacing: "") }
    }

    @Test func serviceAccountGateAndNotesDoNotExpandSnapshots() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = ReadingService(options: LaunchOptions(arguments: ["--demo", "--empty-demo", "--root", root.path]), enrichMetadata: false)
        let requestID = UUID().uuidString
        let denied = await service.handle(ServiceRequest(command: "createItem", requestID: requestID, expectedAccountID: "other", text: "Synthetic text", notes: "Synthetic notes"))
        #expect(denied.error != nil && denied.items.isEmpty)
        let created = await service.handle(ServiceRequest(command: "createItem", requestID: requestID, expectedAccountID: "demo", text: "Synthetic text", notes: "Synthetic notes"))
        let id = try #require(created.createdItemID)
        #expect(created.items.count == 1 && created.notes == nil)
        let snapshot = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(snapshot.notes == nil)
        #expect(!String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).contains("Synthetic notes"))
        let fetched = await service.handle(ServiceRequest(command: "notes", expectedAccountID: "demo", url: id))
        #expect(fetched.notes == "Synthetic notes" && fetched.items.isEmpty)
        let saved = await service.handle(ServiceRequest(command: "saveNotes", expectedAccountID: "demo", url: id, notes: "Edited\n\nlong-form", expectedNotes: "Synthetic notes"))
        #expect(saved.error == nil && saved.items.first?.state == .unread)
        let replay = await service.handle(ServiceRequest(command: "createItem", requestID: requestID, expectedAccountID: "demo", text: "Synthetic text", notes: "Synthetic notes"))
        #expect(replay.items.count == 1)
        let reopened = ReadingService(options: LaunchOptions(arguments: ["--demo", "--empty-demo", "--root", root.path]), enrichMetadata: false)
        let final = await reopened.handle(ServiceRequest(command: "notes", expectedAccountID: "demo", url: id))
        #expect(final.notes == "Edited\n\nlong-form")
    }
}

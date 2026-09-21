import Foundation
import CSQLite
import Testing
@testable import ReadingCore

private let categoryURL = "https://example.org/event?instance_id=1#details"
private let categoryOtherURL = "https://example.org/event?instance_id=2#details"
private let categoryDate = Date(timeIntervalSince1970: 100)
private func categoryOccurrence(_ id: String = "occurrence", url: String = categoryURL, date: TimeInterval = 100) -> ReadingEvent {
    ReadingEvent(id: id, url: url, kind: .occurrence, occurrenceID: id, occurredAt: Date(timeIntervalSince1970: date))
}
private func categoryDefinition(_ eventID: String = "definition", categoryID: String = "category", name: String = "Walks", color: String? = "green", clock: Int64 = 1, device: String = "A") -> ReadingEvent {
    ReadingEvent(id: eventID, url: "", kind: .categoryDefinition, occurrenceID: "", occurredAt: categoryDate,
                 clock: clock, deviceID: device, schemaVersion: 2, categoryID: categoryID, categoryName: name, categoryColor: color)
}
private func categoryAssignment(_ eventID: String = "assignment", categoryID: String = "category", url: String = categoryURL, assigned: Bool = true, clock: Int64 = 2, device: String = "A") -> ReadingEvent {
    ReadingEvent(id: eventID, url: url, kind: .categoryAssignment, occurrenceID: "", occurredAt: categoryDate,
                 clock: clock, deviceID: device, schemaVersion: 2, categoryID: categoryID, assigned: assigned)
}
private func categoryDeletion(_ eventID: String = "deletion", categoryID: String = "category", clock: Int64 = 3) -> ReadingEvent {
    ReadingEvent(id: eventID, url: "", kind: .categoryDeletion, occurrenceID: "", occurredAt: categoryDate,
                 clock: clock, deviceID: "A", schemaVersion: 2, categoryID: categoryID)
}

struct CategoryTests {
    @Test func populatedV1MigrationPreservesEveryEnvelopeFieldAndIndependentCache() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        var old = StoreSnapshot(accountID: "A", deviceID: "original-device")
        old.version = 1
        let occurrence = categoryOccurrence()
        let decision = ReadingEvent(id: "read", url: categoryURL, kind: .decision, occurrenceID: occurrence.occurrenceID,
                                    occurredAt: categoryDate, clock: 9, deviceID: old.deviceID, state: .read)
        let metadata = ReadingEvent(id: "title", url: categoryURL, kind: .metadata, occurrenceID: occurrence.occurrenceID,
                                    occurredAt: categoryDate, clock: 10, title: "Original title")
        old.events = [occurrence, decision, metadata]; old.clock = 23
        old.pendingEventIDs = ["read", "title"]
        old.cloudToken = Data([0, 1, 254, 255])
        old.local = ["selectedConversation": "synthetic-self", "collector.receipt.synthetic": "opaque-receipt", "collector.checkpoint": "12345", "sync.status": "preserved"]
        try fixture.writePayload(JSONEncoder().encode(old))
        let cache = try ContentCache(url: fixture.cacheURL, accountID: "A")
        let cached = ContentReply(accountID: "A", url: categoryURL,
            snapshot: ContentSnapshot(url: categoryURL, title: "Cached title", body: "<p>Cached synthetic article.</p>", fetchedAt: categoryDate, extractorVersion: "test"),
            fetch: ContentFetch(url: categoryURL, status: .ready, attempts: 2))
        try cache.save(cached)
        let cacheBytes = try fixture.readBlob(at: fixture.cacheURL, sql: "SELECT payload FROM content")
        let store = try fixture.store()
        var expected = old; expected.version = 4
        #expect(try store.snapshot() == expected)
        #expect(try JSONDecoder().decode(StoreSnapshot.self, from: fixture.readPayload()) == expected)
        #expect(try ContentCache(url: fixture.cacheURL, accountID: "A").read(url: categoryURL, now: categoryDate) == cached)
        #expect(try fixture.readBlob(at: fixture.cacheURL, sql: "SELECT payload FROM content") == cacheBytes)
        #expect(try fixture.store().snapshot() == expected)
    }

    @Test func failedMigrationLeavesTheV1EnvelopeIntact() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        var old = StoreSnapshot(accountID: "A"); old.version = 1; old.events = [categoryOccurrence()]
        old.pendingEventIDs = ["occurrence"]; old.cloudToken = Data("old-token".utf8)
        let bytes = try JSONEncoder().encode(old)
        try fixture.writePayload(bytes)
        try fixture.execute("CREATE TRIGGER deny_migration BEFORE INSERT ON library BEGIN SELECT RAISE(ABORT, 'synthetic write failure'); END")
        #expect(throws: LibraryError.self) { try fixture.store() }
        #expect(try fixture.readPayload() == bytes)
    }

    @Test func futureStoreVersionFailsWithoutRewritingPayload() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        var future = StoreSnapshot(accountID: "A"); future.version = 99; future.events = [categoryOccurrence()]
        var value = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(future)) as? [String: Any])
        value["futureField"] = ["must": "survive"]
        let bytes = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        try fixture.writePayload(bytes)
        #expect(throws: LibraryError.self) { try fixture.store() }
        #expect(try fixture.readPayload() == bytes)
    }

    @Test func legacyEventWireRoundTripKeepsOptionalCategoryFieldsAbsent() throws {
        let json = #"{"id":"old","url":"https://example.org/a?edition=1","kind":"occurrence","occurrenceID":"old","occurredAt":100,"clock":4,"deviceID":"legacy","title":"Old title"}"#
        let event = try JSONDecoder().decode(ReadingEvent.self, from: Data(json.utf8))
        try event.validate()
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
        #expect(event.schemaVersion == nil)
        #expect(object["schemaVersion"] == nil && object["categoryID"] == nil && object["categoryName"] == nil && object["categoryColor"] == nil && object["assigned"] == nil)
        #expect((object as NSDictionary) == (try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary))
    }

    @Test func legacyDecoderRejectsCategoryKindsRatherThanSilentlyDroppingThem() throws {
        // These are the exact synthesized enum cases used by the previous client.
        struct LegacyRecord: Decodable {
            enum Kind: String, Decodable { case occurrence, decision, undo, metadata }
            var kind: Kind
        }
        #expect(try JSONDecoder().decode(LegacyRecord.self, from: JSONEncoder().encode(categoryOccurrence())).kind == .occurrence)
        for event in [categoryDefinition(), categoryAssignment(), categoryDeletion()] {
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(LegacyRecord.self, from: JSONEncoder().encode(event)) }
        }
    }

    @Test func previouslyValidLegacyIdentityBoundsRemainReplayable() throws {
        var legacy = categoryOccurrence()
        legacy.id = String(repeating: "🦆", count: 65)
        legacy.occurrenceID = String(repeating: "🌲", count: 65)
        legacy.deviceID = String(repeating: "d", count: 300)
        try legacy.validate()
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        var old = StoreSnapshot(accountID: "A"); old.version = 1; old.events = [legacy]; old.pendingEventIDs = [legacy.id]
        try fixture.writePayload(JSONEncoder().encode(old))
        let store = try fixture.store()
        try store.merge([legacy], enqueue: false)
        #expect(try store.snapshot().events == [legacy])
    }

    @Test func categoryCRUDAndIdempotentReplaysAfterDeletion() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store()
        try store.merge([categoryOccurrence()], enqueue: true)
        let create = try store.setCategory(id: "category", name: "  Walks \n", color: "green", requestID: "create")
        #expect(create.categoryName == "Walks" && create.schemaVersion == 2)
        let rename = try store.setCategory(id: "category", name: "Outdoors", color: "blue", requestID: "rename")
        let assignment = try store.assignCategory(url: categoryURL, categoryID: "category", assigned: true, requestID: "assign")
        #expect(CategoryProjection.categories(events: try store.snapshot().events) == [Category(id: "category", name: "Outdoors", color: "blue")])
        let deletion = try store.deleteCategory(id: "category", requestID: "delete")
        let before = try store.snapshot()
        #expect(try store.setCategory(id: "category", name: "Walks", color: "green", requestID: "create") == create)
        #expect(try store.setCategory(id: "category", name: "Outdoors", color: "blue", requestID: "rename") == rename)
        #expect(try store.assignCategory(url: categoryURL, categoryID: "category", assigned: true, requestID: "assign") == assignment)
        #expect(try store.deleteCategory(id: "category", requestID: "delete") == deletion)
        #expect(try store.snapshot() == before)
        #expect(throws: LibraryError.self) { try store.setCategory(id: "category", name: "Different", requestID: "rename") }
        #expect(throws: LibraryError.self) { try store.assignCategory(url: categoryURL, categoryID: "category", assigned: false, requestID: "assign") }
        #expect(throws: LibraryError.self) { try store.setCategory(id: "category", name: "Resurrect", requestID: "new-rename") }
        #expect(throws: LibraryError.self) { try store.assignCategory(url: categoryURL, categoryID: "category", assigned: true, requestID: "new-assignment") }
        #expect(CategoryProjection.categories(events: try store.snapshot().events).isEmpty)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).isEmpty)
        #expect(LibraryProjection.items(events: try store.snapshot().events).map(\.url) == [categoryURL])
        _ = try store.setCategory(id: "fresh-category", name: "Outdoors", color: "blue", requestID: "recreate")
        #expect(CategoryProjection.categories(events: try store.snapshot().events).map(\.id) == ["fresh-category"])
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).isEmpty)
    }

    @Test(arguments: ["", "   ", String(repeating: "🦆", count: 41)])
    func invalidCategoryNamesDoNotMutateStore(name: String) throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store(); let before = try store.snapshot()
        #expect(throws: LibraryError.self) { try store.setCategory(id: "category", name: name) }
        #expect(try store.snapshot() == before)
    }
    @Test func colorPaletteAndShapeValidation() throws {
        for color in Category.colors { try categoryDefinition(color: color).validate() }
        try categoryDefinition(color: nil).validate()
        var malformed = [ReadingEvent]()
        var event = categoryDefinition(); event.categoryColor = "#00ff00"; malformed.append(event)
        event = categoryDefinition(); event.schemaVersion = nil; malformed.append(event)
        event = categoryDefinition(); event.schemaVersion = 3; malformed.append(event)
        event = categoryDefinition(); event.url = categoryURL; malformed.append(event)
        event = categoryDefinition(); event.occurrenceID = "fake"; malformed.append(event)
        event = categoryDefinition(); event.state = .read; malformed.append(event)
        event = categoryDefinition(); event.title = "not categoryName"; malformed.append(event)
        event = categoryDefinition(); event.categoryID = String(repeating: "x", count: 129); malformed.append(event)
        event = categoryDeletion(); event.categoryName = "wrong shape"; malformed.append(event)
        event = categoryAssignment(); event.assigned = nil; malformed.append(event)
        event = categoryAssignment(); event.categoryColor = "green"; malformed.append(event)
        event = categoryAssignment(); event.url = "file:///private/file"; malformed.append(event)
        event = categoryOccurrence(); event.schemaVersion = 2; malformed.append(event)
        event = categoryOccurrence(); event.categoryID = "category"; malformed.append(event)
        for invalid in malformed { #expect(throws: LibraryError.self) { try invalid.validate() } }
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store(); let before = try store.snapshot()
        #expect(throws: LibraryError.self) { try store.merge([categoryDefinition(), malformed[0]], enqueue: true) }
        #expect(try store.snapshot() == before)
    }

    @Test(arguments: [ReadingState.unread, .read])
    func nestedAssignmentAndInverseSurviveReopenWithoutChangingReadingState(state: ReadingState) throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        let store = try fixture.store()
        try store.merge([categoryOccurrence()], enqueue: true)
        _ = try store.decide(url: categoryURL, occurrenceID: "occurrence", state: state)
        _ = try store.setCategory(id: "parent", name: "Parent")
        _ = try store.setCategory(id: "child", name: "Child", parentID: "parent")
        _ = try store.setCategory(id: "existing", name: "Existing")
        _ = try store.assignCategory(url: categoryURL, categoryID: "existing", assigned: true)
        let before = try store.snapshot()
        _ = try store.assignCategory(url: categoryURL, categoryID: "child", assigned: true)
        let reopened = try fixture.store().snapshot()
        #expect(Set(CategoryProjection.assignments(events: reopened.events).map(\.categoryID)) == ["existing", "child"])
        #expect(LibraryProjection.items(events: reopened.events).first?.state == state)
        // The UI undo uses the same inverse assignment, preserving all other categories.
        _ = try store.assignCategory(url: categoryURL, categoryID: "child", assigned: false)
        let undone = try fixture.store().snapshot()
        #expect(CategoryProjection.assignments(events: undone.events) == CategoryProjection.assignments(events: before.events))
        #expect(LibraryProjection.items(events: undone.events) == LibraryProjection.items(events: before.events))
    }

    @Test func assignmentsFollowExactURLAcrossDecisionsUndoAndResends() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store()
        try store.merge([categoryOccurrence(), categoryOccurrence("other", url: categoryOtherURL)], enqueue: true)
        _ = try store.setCategory(id: "category", name: "Walks")
        _ = try store.setCategory(id: "second", name: "Family")
        _ = try store.assignCategory(url: categoryURL, categoryID: "category", assigned: true)
        _ = try store.assignCategory(url: categoryURL, categoryID: "second", assigned: true)
        let expected = [ItemCategory(url: categoryURL, categoryID: "category"), ItemCategory(url: categoryURL, categoryID: "second")]
        for state in [ReadingState.read, .dismissed, .unread] {
            let decision = try store.decide(url: categoryURL, occurrenceID: "occurrence", state: state)
            #expect(CategoryProjection.assignments(events: try store.snapshot().events) == expected)
            _ = try store.undo(eventID: decision.id)
            #expect(CategoryProjection.assignments(events: try store.snapshot().events) == expected)
        }
        try store.merge([categoryOccurrence("resend", date: 200)], enqueue: true)
        #expect(LibraryProjection.items(events: try store.snapshot().events).first?.state == .unread)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events) == expected)
        _ = try store.assignCategory(url: categoryURL, categoryID: "category", assigned: false)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events) == [ItemCategory(url: categoryURL, categoryID: "second")])
        #expect(throws: LibraryError.self) { try store.assignCategory(url: "https://example.org/unsaved", categoryID: "second", assigned: true) }
    }

    @Test(arguments: [false, true])
    func deletionWinsEvenAgainstLaterRenameAndAssignment(reverse: Bool) throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store()
        var events = [categoryOccurrence(), categoryDefinition(), categoryDeletion(clock: 2),
                      categoryDefinition("delayed-rename", name: "Resurrected", clock: 99, device: "Z"),
                      categoryAssignment("delayed-assignment", clock: 100, device: "Z")]
        if reverse { events.reverse() }
        for event in events { try store.merge([event], enqueue: false) }
        #expect(CategoryProjection.categories(events: try store.snapshot().events).isEmpty)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).isEmpty)
        #expect(try store.snapshot().events.count == events.count)
        #expect(LibraryProjection.items(events: try store.snapshot().events).map(\.url) == [categoryURL])
        try store.merge(events, enqueue: false)
        #expect(try store.snapshot().events.count == events.count)
    }

    @Test func concurrentTupleOrderAndStableProjectionSorting() throws {
        let definitions = [categoryDefinition("clock", name: "Clock wins", clock: 20, device: "A"),
                           categoryDefinition("device", name: "Device loses", clock: 19, device: "Z"),
                           categoryDefinition("a", categoryID: "tie", name: "Old", clock: 20, device: "Z"),
                           categoryDefinition("z", categoryID: "tie", name: "Clock wins", clock: 20, device: "Z")]
        let assignments = [categoryAssignment("add", clock: 21, device: "A"),
                           categoryAssignment("remove", assigned: false, clock: 21, device: "Z"),
                           categoryAssignment("z-add", categoryID: "tie", clock: 22, device: "A"),
                           categoryAssignment("a-remove", categoryID: "tie", assigned: false, clock: 22, device: "A")]
        let events = [categoryOccurrence()] + definitions + assignments
        let expectedCategories = [Category(id: "category", name: "Clock wins", color: "green"), Category(id: "tie", name: "Clock wins", color: "green")]
        for offset in events.indices {
            let reordered = Array(events[offset...]) + Array(events[..<offset])
            for order in [reordered, Array(reordered.reversed())] {
                #expect(CategoryProjection.categories(events: order) == expectedCategories)
                #expect(CategoryProjection.assignments(events: order) == [ItemCategory(url: categoryURL, categoryID: "tie")])
            }
        }
    }

    @Test func assignmentBeforeDefinitionAndOccurrenceIsRetainedUntilBothArrive() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store()
        try store.merge([categoryAssignment()], enqueue: false)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).isEmpty)
        try store.merge([categoryDefinition()], enqueue: false)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).isEmpty)
        try store.merge([categoryOccurrence()], enqueue: false)
        #expect(CategoryProjection.assignments(events: try store.snapshot().events) == [ItemCategory(url: categoryURL, categoryID: "category")])
    }

    @Test func offlineEditsSyncUsingTheExistingImmutableEventOutbox() async throws {
        let first = try CategoryFixture(), second = try CategoryFixture(); defer { first.remove(); second.remove() }
        let a = try first.store(), b = try second.store(), cloud = CategoryFixtureCloud()
        try a.merge([categoryOccurrence()], enqueue: true)
        _ = try a.setCategory(id: "category", name: "Offline walks", color: "purple", requestID: "create")
        _ = try a.assignCategory(url: categoryURL, categoryID: "category", assigned: true, requestID: "assign")
        let before = try a.snapshot()
        await cloud.setAccount(.unavailable)
        #expect(await SyncCoordinator(store: a, transport: cloud).run().phase == "waiting")
        #expect(try a.snapshot().events == before.events && a.snapshot().pendingEventIDs == before.pendingEventIDs)
        #expect(await cloud.uploadCalls == 0)
        await cloud.setAccount(.available("A"))
        #expect(await SyncCoordinator(store: a, transport: cloud).run(force: true).phase == "synced")
        #expect(try a.snapshot().pendingEventIDs.isEmpty)
        #expect(await SyncCoordinator(store: b, transport: cloud).run().phase == "synced")
        #expect(CategoryProjection.categories(events: try b.snapshot().events) == CategoryProjection.categories(events: try a.snapshot().events))
        #expect(CategoryProjection.assignments(events: try b.snapshot().events) == CategoryProjection.assignments(events: try a.snapshot().events))
        _ = try b.deleteCategory(id: "category", requestID: "delete")
        _ = await SyncCoordinator(store: b, transport: cloud).run(force: true)
        _ = await SyncCoordinator(store: a, transport: cloud).run(force: true)
        #expect(CategoryProjection.categories(events: try a.snapshot().events).isEmpty)
        #expect(CategoryProjection.assignments(events: try a.snapshot().events).isEmpty)
        #expect(LibraryProjection.items(events: try a.snapshot().events).count == 1)
        #expect(await cloud.records.count == 4)
    }

    @Test func invalidCategoryPageRollsBackEventsAndTokenTogether() async throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store(), cloud = CategoryFixtureCloud()
        try store.merge([categoryOccurrence()], enqueue: false)
        try store.transaction { $0.cloudToken = Data("old-token".utf8) }
        let before = try store.snapshot()
        var invalid = categoryAssignment(); invalid.schemaVersion = 99
        await cloud.seed([categoryDefinition(), invalid])
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        #expect(status.phase == "failed" && status.detail.contains("newer Later version"))
        #expect(try store.snapshot().events == before.events)
        #expect(try store.snapshot().cloudToken == before.cloudToken)
        #expect(try store.snapshot().pendingEventIDs == before.pendingEventIDs)
        #expect(await cloud.uploadCalls == 0)
    }

    @Test func categoriesStayScopedToAccountAndAccountChangeBlocksUpload() async throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let a = try fixture.store()
        _ = try a.setCategory(id: "category", name: "Account A")
        let before = try a.snapshot()
        #expect(throws: LibraryError.self) { try LibraryStore(url: a.url, accountID: "B") }
        #expect(try a.snapshot() == before)
        let b = try LibraryStore(url: fixture.root.appendingPathComponent("B.sqlite3"), accountID: "B")
        #expect(CategoryProjection.categories(events: try b.snapshot().events).isEmpty)
        let cloud = CategoryFixtureCloud(); await cloud.setAccount(.available("B"))
        #expect(await SyncCoordinator(store: a, transport: cloud).run().phase == "paused")
        #expect(await cloud.uploadCalls == 0)
        #expect(try a.snapshot().pendingEventIDs == before.pendingEventIDs)
    }

    @Test func exhaustedClockFailsWithoutMutationAndStillAcknowledgesRetries() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }; let store = try fixture.store()
        try store.merge([categoryOccurrence()], enqueue: true)
        let existing = try store.setCategory(id: "category", name: "Walks", requestID: "create")
        let decision = try store.decide(url: categoryURL, occurrenceID: "occurrence", state: .read, requestID: "read")
        try store.transaction { $0.clock = Int64.max }
        let before = try store.snapshot()
        #expect(throws: LibraryError.self) { try store.setCategory(id: "new", name: "New") }
        #expect(throws: LibraryError.self) { try store.assignCategory(url: categoryURL, categoryID: "category", assigned: true) }
        #expect(throws: LibraryError.self) { try store.deleteCategory(id: "category") }
        #expect(throws: LibraryError.self) { try store.decide(url: categoryURL, occurrenceID: "occurrence", state: .dismissed) }
        #expect(throws: LibraryError.self) { try store.undo(eventID: decision.id) }
        #expect(try store.snapshot() == before)
        #expect(try store.setCategory(id: "category", name: "Walks", requestID: "create") == existing)
    }
}

@Suite struct SubcategoryTests {
    @Test func subcategoriesRoundTripThroughSyncAndCanMoveToRoot() async throws {
        let first = try CategoryFixture(), second = try CategoryFixture()
        defer { first.remove(); second.remove() }
        let a = try first.store(), b = try second.store(), cloud = CategoryFixtureCloud()
        _ = try a.setCategory(id: "parent", name: "Travel")
        _ = try a.setCategory(id: "child", name: "Japan", parentID: "parent")
        #expect(await SyncCoordinator(store: a, transport: cloud).run().phase == "synced")
        #expect(await SyncCoordinator(store: b, transport: cloud).run().phase == "synced")
        #expect(CategoryProjection.categories(events: try b.snapshot().events).first { $0.id == "child" }?.parentID == "parent")
        _ = try b.setCategory(id: "child", name: "Japan")
        _ = await SyncCoordinator(store: b, transport: cloud).run(force: true)
        _ = await SyncCoordinator(store: a, transport: cloud).run(force: true)
        #expect(CategoryProjection.categories(events: try a.snapshot().events).allSatisfy { $0.parentID == nil })
    }

    @Test func hierarchyPersistsRejectsCyclesAndPreservesChildrenOnDeletion() throws {
        let fixture = try CategoryFixture(); defer { fixture.remove() }
        let store = try fixture.store()
        _ = try store.setCategory(id: "parent", name: "Travel")
        let child = try store.setCategory(id: "child", name: "Japan", parentID: "parent", requestID: "child-create")
        _ = try store.setCategory(id: "leaf", name: "Kyoto", parentID: "child")
        try store.merge([categoryOccurrence()], enqueue: true)
        _ = try store.assignCategory(url: categoryURL, categoryID: "leaf", assigned: true)
        let categories = CategoryProjection.categories(events: try fixture.store().snapshot().events)
        #expect(CategoryProjection.descendantIDs(of: "parent", in: categories) == ["parent", "child", "leaf"])
        #expect(CategoryProjection.path(for: categories.first { $0.id == "leaf" }!, in: categories) == "Travel › Japan › Kyoto")
        #expect(throws: LibraryError.self) { try store.setCategory(id: "parent", name: "Travel", parentID: "leaf") }
        #expect(throws: LibraryError.self) { try store.setCategory(id: "bad", name: "Bad", parentID: "missing") }
        _ = try store.deleteCategory(id: "parent")
        #expect(try store.setCategory(id: "child", name: "Japan", parentID: "parent", requestID: "child-create") == child)
        let after = CategoryProjection.categories(events: try store.snapshot().events)
        #expect(after.first { $0.id == "child" }?.parentID == nil)
        #expect(after.first { $0.id == "leaf" }?.parentID == "child")
        #expect(CategoryProjection.assignments(events: try store.snapshot().events).count == 1)
    }

    @Test func concurrentCyclesAndMissingParentsConverge() throws {
        var a = categoryDefinition("a", categoryID: "a", name: "A")
        var b = categoryDefinition("b", categoryID: "b", name: "B")
        a.schemaVersion = 3; a.categoryParentID = "b"
        b.schemaVersion = 3; b.categoryParentID = "a"
        try a.validate(); try b.validate()
        #expect(CategoryProjection.categories(events: [a]).first?.parentID == nil)
        let forward = CategoryProjection.categories(events: [a, b])
        #expect(forward == CategoryProjection.categories(events: [b, a]))
        #expect(forward.allSatisfy { $0.parentID == nil })
        b.categoryParentID = nil; b.schemaVersion = 2
        #expect(CategoryProjection.categories(events: [a, b]).first { $0.id == "a" }?.parentID == "b")
        a.schemaVersion = 2
        #expect(throws: LibraryError.self) { try a.validate() }
        a.schemaVersion = 3; a.categoryParentID = "a"
        #expect(throws: LibraryError.self) { try a.validate() }
    }
}

private struct CategoryFixture {
    let root: URL
    var databaseURL: URL { root.appendingPathComponent("library.sqlite3") }
    var cacheURL: URL { databaseURL.appendingPathExtension("content.sqlite3") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("category-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
    func store() throws -> LibraryStore { try LibraryStore(url: databaseURL, accountID: "A") }
    func writePayload(_ bytes: Data) throws {
        try withDatabase(databaseURL) { db in
            guard sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS library (id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL)", nil, nil, nil) == SQLITE_OK else { throw CategoryFixtureError.sqlite }
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO library VALUES(1,?)", -1, &statement, nil) == SQLITE_OK else { throw CategoryFixtureError.sqlite }
            defer { sqlite3_finalize(statement) }
            let result = bytes.withUnsafeBytes { sqlite3_bind_blob(statement, 1, $0.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            guard result == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else { throw CategoryFixtureError.sqlite }
        }
    }
    func execute(_ sql: String) throws {
        try withDatabase(databaseURL) { db in
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw CategoryFixtureError.sqlite }
        }
    }
    func readPayload() throws -> Data { try readBlob(at: databaseURL, sql: "SELECT payload FROM library WHERE id=1") }
    func readBlob(at url: URL, sql: String) throws -> Data {
        try withDatabase(url) { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw CategoryFixtureError.sqlite }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { throw CategoryFixtureError.sqlite }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
        }
    }
    private func withDatabase<T>(_ url: URL, body: (OpaquePointer) throws -> T) throws -> T {
        var pointer: OpaquePointer?
        guard sqlite3_open(url.path, &pointer) == SQLITE_OK, let pointer else { throw CategoryFixtureError.sqlite }
        defer { sqlite3_close(pointer) }
        return try body(pointer)
    }
}
private enum CategoryFixtureError: Error { case sqlite }

private actor CategoryFixtureCloud: CloudTransport {
    var account: CloudAccountState = .available("A")
    var records: [ReadingEvent] = []
    var uploadCalls = 0
    func setAccount(_ value: CloudAccountState) { account = value }
    func seed(_ events: [ReadingEvent]) { records = events }
    func accountState() async throws -> CloudAccountState { account }
    func prepare(accountID: String) async throws {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
    }
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
        uploadCalls += 1
        for event in events {
            if let existing = records.first(where: { $0.id == event.id }) {
                guard existing == event else { throw CloudSyncError.conflictingEvent }
            } else { records.append(event) }
        }
        return CloudUploadResult(acknowledged: Set(events.map(\.id)))
    }
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
        return CloudPage(events: records, token: Data("category-token".utf8))
    }
}

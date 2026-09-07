import Foundation
import Testing
@testable import InboxCore

@MainActor struct ReviewSessionTests {
    private func item(_ number: Int, workflow: String = "inbox", state: String = "active") -> InboxItem {
        InboxItem(id: String(format: "00000000-0000-4000-8000-%012d", number), title: "Reference \(number)",
                  notes: "Keep these notes", workflow: workflow, labels: ["personal"],
                  urls: ["https://example.test/\(number)"], state: state, revision: 1,
                  updated_at: "2026-09-07", captured_at: String(format: "2026-08-%02dT00:00:00Z", number))
    }
    private func receipt(_ item: InboxItem, for action: PendingAction) -> InboxItem {
        var saved = item
        saved.revision = (action.revision ?? 0) + 1
        if let workflow = action.changes.workflow { saved.workflow = workflow }
        if let state = action.changes.state { saved.state = state }
        return saved
    }

    @Test func choosesTenOldestUniqueActiveInboxItemsWithStableTies() {
        let input = Array((1...15).map { item($0) }.reversed()) + [item(1), item(16, workflow: "explore"), item(17, state: "done")]
        let review = ReviewSession(items: input)
        #expect(review.ids == (1...10).map { item($0).id })
        #expect(!review.needsRefresh)
        var legacy = item(1); legacy.captured_at = nil
        #expect(ReviewSession(items: [legacy]).needsRefresh)
    }

    @Test func queuedChangeAdvancesOnlyAfterPersistedMacReceipt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = try Outbox(file: root.appendingPathComponent("state.json"))
        let original = item(1)
        let review = ReviewSession(items: [original, item(2)])
        let action = try #require(review.begin(original.id, outcome: .explore))
        try box.enqueue(action)
        review.reconcile(box.state)
        #expect(review.current?.id == original.id)
        #expect(review.current?.workflow == "inbox")
        #expect(review.results.isEmpty && review.undo == nil)
        #expect(review.begin(original.id, outcome: .archive) == nil)
        #expect(action.changes == ItemChanges(workflow: "explore"))
        let saved = receipt(original, for: action)
        try box.confirm(action, item: saved)
        let restarted = try Outbox(file: root.appendingPathComponent("state.json"))
        review.reconcile(restarted.state)
        #expect(review.current?.id == item(2).id)
        #expect(review.savedCount == 1)
        #expect(review.items[original.id]?.notes == original.notes)
        #expect(review.items[original.id]?.labels == original.labels)
        review.reconcile(restarted.state)
        #expect(review.position == 1) // repeated receipt never advances twice
    }

    @Test func explicitTargetAndNavigationChangesPreventLateSelectionHijack() throws {
        let review = ReviewSession(items: [item(1), item(2), item(3)])
        let other = try #require(review.begin(item(2).id, outcome: .archive))
        var state = LocalState()
        state.receipts[other.id.uuidString] = receipt(item(2), for: other)
        review.reconcile(state)
        #expect(review.current?.id == item(1).id)
        #expect(review.items[item(2).id]?.state == "archived")
        let first = try #require(review.begin(item(1).id, outcome: .implement))
        review.move(1); review.move(-1)
        state.receipts[first.id.uuidString] = receipt(item(1), for: first)
        review.reconcile(state)
        #expect(review.current?.id == item(1).id)
    }

    @Test func failureRetainsSelectionAndRequiresFreshReviewAfterConflict() throws {
        let review = ReviewSession(items: [item(1), item(2)])
        let first = try #require(review.begin(item(1).id, outcome: .explore))
        review.submissionFailed(first.id, message: "Disk full")
        #expect(review.results.isEmpty && !review.hasPending)
        let retry = try #require(review.begin(item(1).id, outcome: .explore))
        var state = LocalState()
        state.rejections[retry.id.uuidString] = "Changed on another device"
        review.reconcile(state)
        #expect(review.current?.id == item(1).id && review.undo == nil)
        #expect(review.begin(item(1).id, outcome: .explore) == nil)
        var latest = item(1); latest.revision = 3; latest.notes = "New note"
        review.reload([latest, item(2), item(3)])
        let fresh = try #require(review.begin(item(1).id, outcome: .explore))
        #expect(fresh.revision == 3)
        #expect(fresh.changes.notes == nil)
        #expect(review.ids.count == 2)
    }

    @Test func undoRestoresOnlyClassificationWithoutRewinding() throws {
        let review = ReviewSession(items: [item(1), item(2)])
        let action = try #require(review.begin(item(1).id, outcome: .archive))
        let saved = receipt(item(1), for: action)
        var state = LocalState(); state.receipts[action.id.uuidString] = saved
        review.reconcile(state)
        let undo = try #require(review.beginUndo())
        #expect(undo.itemID == item(1).id)
        #expect(undo.revision == 2)
        #expect(undo.changes == ItemChanges(state: "active"))
        state.receipts[undo.id.uuidString] = receipt(saved, for: undo)
        review.reconcile(state)
        #expect(review.position == 1)
        #expect(review.undo == nil && review.savedCount == 0)
        #expect(review.items[item(1).id]?.state == "active")
    }

    @Test func staleUndoCannotOverwriteNewerEditOrConsumeNewerUndo() throws {
        let review = ReviewSession(items: [item(1), item(2)])
        let first = try #require(review.begin(item(1).id, outcome: .explore))
        var state = LocalState(); state.receipts[first.id.uuidString] = receipt(item(1), for: first)
        review.reconcile(state)
        let oldUndo = try #require(review.beginUndo())
        let second = try #require(review.begin(item(2).id, outcome: .implement))
        state.receipts[second.id.uuidString] = receipt(item(2), for: second)
        review.reconcile(state)
        state.receipts[oldUndo.id.uuidString] = receipt(receipt(item(1), for: first), for: oldUndo)
        review.reconcile(state)
        #expect(review.undo?.itemID == item(2).id)
        #expect(review.position == 2)
        var newer = item(2); newer.revision = 10; newer.workflow = "explore"
        review.reload([newer])
        let conflictingUndo = try #require(review.beginUndo())
        #expect(conflictingUndo.revision == 2) // retain the revision being undone
        state.rejections[conflictingUndo.id.uuidString] = "Changed on another device"
        review.reconcile(state)
        #expect(review.undo?.blocked == true)
        #expect(review.items[item(2).id] == newer)
    }

    @Test func skipDoesNotWriteAndQueueNeverRefillsOrWraps() {
        let original = [item(1), item(2)]
        let review = ReviewSession(items: original)
        review.skip(item(1).id)
        review.reload(original + [item(3)])
        #expect(review.ids == original.map(\.id))
        review.skip(item(2).id)
        #expect(review.complete && review.current == nil)
        #expect(review.skippedCount == 2 && review.savedCount == 0)
        #expect(!review.hasPending && review.undo == nil)
        #expect(review.items[item(1).id] == original[0])
        review.move(1)
        #expect(review.current?.id == item(2).id)
    }

    @Test func staleReloadAndUnrelatedReceiptsCannotChangeReview() throws {
        let review = ReviewSession(items: [item(1)])
        let action = try #require(review.begin(item(1).id, outcome: .implement))
        var state = LocalState(); state.receipts[action.id.uuidString] = item(2)
        review.reconcile(state)
        #expect(review.hasPending && review.results.isEmpty)
        state.receipts[action.id.uuidString] = receipt(item(1), for: action)
        review.reconcile(state)
        review.reload([item(1)])
        #expect(review.items[item(1).id]?.workflow == "implement")
        #expect(review.complete)
    }
}

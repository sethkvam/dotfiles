import Foundation
import Testing
@testable import InboxCore

@MainActor private final class SyncSignal {
    private(set) var count = 0
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []
    func advance() {
        count += 1
        let ready = waiters.filter { $0.0 <= count }
        waiters.removeAll { $0.0 <= count }
        ready.forEach { $0.1.resume() }
    }
    func wait(_ target: Int) async {
        if count >= target { return }
        await withCheckedContinuation { waiters.append((target, $0)) }
    }
}

@MainActor private final class SyncGate<Value: Sendable> {
    let entered = SyncSignal()
    private var continuation: CheckedContinuation<Value, Never>?
    func wait() async -> Value {
        await withCheckedContinuation {
            continuation = $0
            entered.advance()
        }
    }
    func release(_ value: Value) { continuation?.resume(returning: value); continuation = nil }
}

@MainActor private final class SyncTransport: InboxTransport {
    var read: () async throws -> [InboxItem] = { [] }
    var send: (PendingAction) async throws -> InboxItem = { _ in throw DeliveryError.invalidReceipt }
    var reads = 0
    var actions: [PendingAction] = []
    var active = 0
    var maximumActive = 0
    func items() async throws -> [InboxItem] {
        active += 1; maximumActive = max(maximumActive, active); reads += 1
        defer { active -= 1 }
        return try await read()
    }
    func deliver(_ action: PendingAction) async throws -> InboxItem {
        active += 1; maximumActive = max(maximumActive, active); actions.append(action)
        defer { active -= 1 }
        return try await send(action)
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct InboxSynchronizerTests {
    private func item(revision: Int = 1) -> InboxItem {
        InboxItem(id: "00000000-0000-4000-8000-000000000001", title: "Original", notes: "Keep original draft",
                  workflow: "inbox", labels: [], urls: [], state: "active", revision: revision,
                  updated_at: "2026-09-07", captured_at: "2026-09-07T00:00:00Z")
    }
    private func box() throws -> (Outbox, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let box = try Outbox(file: folder.appendingPathComponent("state.json"))
        try box.update { $0.origin = "https://inbox.test" }
        return (box, folder)
    }

    @Test func restoredSnapshotReplacesHigherRevisionsWithoutChangingPendingReview() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let original = item(revision: 9)
        try box.update { $0.items = [original] }
        let review = ReviewSession(items: box.state.items)
        let action = try #require(review.begin(original.id, outcome: .explore))
        try box.enqueue(action)
        let transport = SyncTransport()
        transport.read = { [item(revision: 2)] }
        transport.send = { _ in throw URLError(.notConnectedToInternet) }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        await sync.synchronize()
        review.reconcile(box.state)
        #expect(box.state.items == [item(revision: 2)])
        #expect(box.state.pending == [action])
        #expect(review.current == original)
        #expect(review.hasPending && review.results.isEmpty)
        #expect(try Outbox(file: folder.appendingPathComponent("state.json")).state.pending == [action])
    }

    @Test func lostResponseRetriesSameUUIDThenReadsBeyondFrozenReceipt() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let action = PendingAction(changes: ItemChanges(title: "Original", workflow: "inbox"))
        try box.enqueue(action)
        let transport = SyncTransport()
        transport.read = { [item(revision: 5)] }
        transport.send = { _ in
            if transport.actions.count == 1 { throw URLError(.networkConnectionLost) }
            return item(revision: 1)
        }
        var confirmations = 0
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport }) {
            if case .confirmed = $0 { confirmations += 1 }
        }
        await sync.synchronize()
        #expect(box.state.pending == [action] && confirmations == 0)
        await sync.synchronize()
        #expect(transport.actions == [action, action])
        #expect(box.state.receipts[action.id.uuidString] == item(revision: 1))
        #expect(box.state.items == [item(revision: 5)])
        #expect(box.state.pending.isEmpty && confirmations == 1)
        #expect(transport.reads == 3)
    }

    @Test func concurrentRefreshWaitsForDeliveryAndIncludesNewQueuedActions() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let first = PendingAction(changes: ItemChanges(title: "First", workflow: "inbox"))
        let second = PendingAction(changes: ItemChanges(title: "Second", workflow: "inbox"))
        try box.enqueue(first)
        let gate = SyncGate<InboxItem>()
        let transport = SyncTransport()
        transport.send = { action in action.id == first.id ? await gate.wait() : item() }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        let delivery = Task { await sync.synchronize() }
        await gate.entered.wait(1)
        let requested = SyncSignal()
        let refresh = Task { requested.advance(); await sync.synchronize() }
        await requested.wait(1)
        try box.enqueue(second)
        #expect(transport.reads == 1)
        gate.release(item())
        await delivery.value; await refresh.value
        #expect(transport.maximumActive == 1)
        #expect(transport.actions == [first, second])
        #expect(box.state.pending.isEmpty)
    }

    @Test func receiptPersistenceFailureRetainsOriginalRetryAndNeverConfirms() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let action = PendingAction(changes: ItemChanges(title: "Original", workflow: "inbox"))
        try box.enqueue(action)
        let file = folder.appendingPathComponent("state.json")
        let transport = SyncTransport()
        transport.send = { _ in
            // Keep the durable bytes, but make the destination an unwritable
            // directory so the final atomic rename fails after a real receipt.
            try FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("preserved.json"))
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            return item()
        }
        var confirmations = 0
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport }) {
            if case .confirmed = $0 { confirmations += 1 }
        }
        await sync.synchronize()
        #expect(confirmations == 0)
        #expect(box.state.pending == [action] && box.state.receipts.isEmpty)
        #expect(try Outbox(file: folder.appendingPathComponent("preserved.json")).state.pending == [action])
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: folder.appendingPathComponent("preserved.json"), to: file)
        transport.send = { _ in item() }
        await sync.synchronize()
        #expect(transport.actions == [action, action])
        #expect(confirmations == 1 && box.state.pending.isEmpty)
    }

    @Test func conflictKeepsDraftAndDurableRejectionWithoutAutomaticReplay() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let action = PendingAction(itemID: item().id, revision: 1, changes: ItemChanges(notes: "My unsaved notes"))
        try box.enqueue(action)
        let transport = SyncTransport()
        transport.read = { [item(revision: 3)] }
        transport.send = { _ in throw DeliveryError.rejected(409) }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        await sync.synchronize(); await sync.synchronize()
        #expect(transport.actions == [action])
        #expect(box.state.pending.first?.changes == action.changes)
        #expect(box.state.pending.first?.revision == 1)
        #expect(box.state.rejections[action.id.uuidString] != nil)
        try box.update { $0.pending.removeAll() }
        try box.enqueue(action)
        #expect(box.state.pending.isEmpty)
    }

    @Test func relayReceiptInvalidatesOlderReadWithoutUsingRevisionAsClock() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let action = PendingAction(changes: ItemChanges(title: "Original", workflow: "inbox"))
        try box.enqueue(action)
        let gate = SyncGate<[InboxItem]>()
        let transport = SyncTransport(); transport.read = { await gate.wait() }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        let request = Task { await sync.synchronize() }
        await gate.entered.wait(1)
        let date = Date(timeIntervalSince1970: 100)
        try box.update { $0.lastRefresh = date }
        try box.confirm(action, item: item(revision: 8))
        sync.invalidateRead()
        gate.release([item(revision: 2)])
        await request.value
        #expect(box.state.items == [item(revision: 8)])
        #expect(box.state.lastRefresh == date)
        transport.read = { [item(revision: 2)] }
        await sync.synchronize()
        #expect(box.state.items == [item(revision: 2)])
        #expect(box.state.receipts[action.id.uuidString] == item(revision: 8))
    }

    @Test func canceledForegroundReadSettlesBeforeRestartAndCannotReplaceCache() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        try box.update { $0.items = [item(revision: 8)] }
        let gate = SyncGate<[InboxItem]>()
        let transport = SyncTransport(); transport.read = { await gate.wait() }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        let paused = SyncSignal()
        let runner = ForegroundRefresh(operation: { await sync.synchronize() }, pause: {
            paused.advance(); try await Task.sleep(for: .seconds(3600))
        })
        let first = Task { await runner.run() }
        await gate.entered.wait(1)
        first.cancel(); await first.value
        let attached = SyncSignal()
        let second = Task { attached.advance(); await runner.run() }
        await attached.wait(1)
        #expect(transport.reads == 1)
        gate.release([item(revision: 1)])
        await gate.entered.wait(2)
        #expect(box.state.items == [item(revision: 8)])
        gate.release([item(revision: 2)])
        await paused.wait(1)
        #expect(box.state.items == [item(revision: 2)])
        #expect(transport.maximumActive == 1)
        second.cancel(); await second.value
    }

    @Test func multipleActiveScenesShareLoopAndDelayBeginsAfterRequestCompletes() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let gate = SyncGate<[InboxItem]>()
        let transport = SyncTransport(); transport.read = { await gate.wait() }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        let delay = SyncGate<Void>()
        let runner = ForegroundRefresh(operation: { await sync.synchronize() }, pause: {
            await delay.wait(); try Task.checkCancellation()
        })
        let first = Task { await runner.run() }
        await gate.entered.wait(1)
        let attached = SyncSignal()
        let second = Task { attached.advance(); await runner.run() }
        await attached.wait(1)
        #expect(transport.reads == 1 && delay.entered.count == 0)
        first.cancel(); await first.value
        gate.release([item()])
        await delay.entered.wait(1)
        #expect(box.state.items == [item()])
        delay.release(())
        await gate.entered.wait(2)
        gate.release([item(revision: 2)])
        await delay.entered.wait(2)
        second.cancel(); await second.value
        delay.release(())
        #expect(transport.reads == 2 && transport.maximumActive == 1)
    }

    @Test func replayedRelayReceiptAcknowledgesWithoutReplacingRestoredSnapshot() throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let action = PendingAction(changes: ItemChanges(title: "Original", workflow: "inbox"))
        try box.enqueue(action)
        let latest = Date(timeIntervalSince1970: 200)
        try box.update { $0.items = [item(revision: 2)]; $0.lastRefresh = latest }
        try box.confirm(action, item: item(revision: 8), updateCache: false)
        #expect(box.state.items == [item(revision: 2)])
        #expect(box.state.lastRefresh == latest)
        #expect(box.state.pending.isEmpty)
        #expect(box.state.receipts[action.id.uuidString] == item(revision: 8))
        #expect(try Outbox(file: folder.appendingPathComponent("state.json")).state.items == [item(revision: 2)])
    }

    @Test func cancellationAfterKnownReceiptPersistsItAndStopsFurtherDelivery() async throws {
        let (box, folder) = try box(); defer { try? FileManager.default.removeItem(at: folder) }
        let first = PendingAction(changes: ItemChanges(title: "First", workflow: "inbox"))
        let second = PendingAction(changes: ItemChanges(title: "Second", workflow: "inbox"))
        try box.enqueue(first); try box.enqueue(second)
        let gate = SyncGate<InboxItem>()
        let transport = SyncTransport(); transport.send = { _ in await gate.wait() }
        let sync = InboxSynchronizer(outbox: box, makeClient: { _ in transport })
        let task = Task { await sync.synchronize() }
        await gate.entered.wait(1)
        task.cancel(); gate.release(item())
        await task.value
        #expect(box.state.receipts[first.id.uuidString] == item())
        #expect(box.state.pending == [second])
        #expect(transport.actions == [first])
    }
}

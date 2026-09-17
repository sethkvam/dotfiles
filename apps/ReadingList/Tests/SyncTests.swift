import XCTest
@testable import ReadingCore

private actor FixtureCloud: CloudTransport {
    var account: CloudAccountState = .available("A")
    var records: [ReadingEvent] = []
    var uploadCalls = 0
    var fetchCalls = 0
    var acceptedIDs: Set<String>?
    var failAfterWrite = false
    var expireOnce = false
    var recreateOnce = false
    var changeAfterFetch = false
    var changeAfterUpload = false
    var pages: [CloudPage] = []
    func setAccount(_ state: CloudAccountState) { account = state }
    func configure(records: [ReadingEvent] = [], acceptedIDs: Set<String>? = nil,
                   failAfterWrite: Bool = false, expireOnce: Bool = false, recreateOnce: Bool = false,
                   changeAfterFetch: Bool = false, changeAfterUpload: Bool = false, pages: [CloudPage] = []) {
        self.records = records; self.acceptedIDs = acceptedIDs; self.failAfterWrite = failAfterWrite
        self.expireOnce = expireOnce; self.recreateOnce = recreateOnce
        self.changeAfterFetch = changeAfterFetch; self.changeAfterUpload = changeAfterUpload; self.pages = pages
    }
    func accountState() async throws -> CloudAccountState { account }
    func prepare(accountID: String) async throws {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
        if recreateOnce { recreateOnce = false; throw CloudSyncError.zoneMissing }
    }
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
        uploadCalls += 1
        let accepted = events.filter { acceptedIDs?.contains($0.id) ?? true }
        for event in accepted where !records.contains(where: { $0.id == event.id }) { records.append(event) }
        if changeAfterUpload { account = .available("B") }
        if failAfterWrite { failAfterWrite = false; throw CloudSyncError.transient(retryAfter: 90) }
        return CloudUploadResult(acknowledged: Set(accepted.map(\.id)), retryAfter: 60)
    }
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage {
        guard account == .available(accountID) else { throw CloudSyncError.accountChanged }
        fetchCalls += 1
        if expireOnce { expireOnce = false; throw CloudSyncError.tokenExpired }
        if changeAfterFetch { account = .available("B") }
        if !pages.isEmpty { return pages.removeFirst() }
        return CloudPage(events: records, token: Data("token".utf8))
    }
}

private actor SuspendedAccountCloud: CloudTransport {
    private var first: CheckedContinuation<CloudAccountState, Never>?
    private var calls = 0
    func accountState() async throws -> CloudAccountState {
        calls += 1
        if calls == 1 { return await withCheckedContinuation { first = $0 } }
        return .available("B")
    }
    var isSuspended: Bool { first != nil }
    func releaseOldAccount() { first?.resume(returning: .available("A")); first = nil }
    func prepare(accountID: String) async throws { }
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult { .init(acknowledged: []) }
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage { .init(events: [], token: Data()) }
}

final class SyncTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sync-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private func store(account: String = "A") throws -> LibraryStore {
        try LibraryStore(url: directory().appendingPathComponent("library.sqlite3"), accountID: account)
    }
    private func occurrence(_ id: String = "first", date: Double = 1) -> ReadingEvent {
        ReadingEvent(id: id, url: "https://example.org/read", kind: .occurrence,
                     occurrenceID: id, occurredAt: Date(timeIntervalSince1970: date))
    }

    func testPartialAcknowledgementAndDurableBackoff() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence(), occurrence("second", date: 2)], enqueue: true)
        await cloud.configure(acceptedIDs: ["first"])
        let now = Date(timeIntervalSince1970: 100)
        let status = await SyncCoordinator(store: store, transport: cloud).run(now: now)
        XCTAssertEqual(status.phase, "waiting")
        XCTAssertEqual(status.retryAt, now.addingTimeInterval(60))
        XCTAssertEqual(try store.snapshot().pendingEventIDs, ["second"])
        let reopened = try LibraryStore(url: store.url, accountID: "A")
        XCTAssertEqual(try SyncStatus.read(from: reopened), status)
        _ = await SyncCoordinator(store: reopened, transport: cloud).run(now: now.addingTimeInterval(10))
        let calls = await cloud.uploadCalls
        XCTAssertEqual(calls, 1)
        await cloud.configure()
        _ = await SyncCoordinator(store: reopened, transport: cloud).run(now: now.addingTimeInterval(61))
        XCTAssertTrue(try reopened.snapshot().pendingEventIDs.isEmpty)
    }

    func testInterruptedRemoteWriteReplaysWithoutDuplicate() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: true)
        await cloud.configure(failAfterWrite: true)
        _ = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(try store.snapshot().pendingEventIDs, ["first"])
        let reopened = try LibraryStore(url: store.url, accountID: "A")
        _ = await SyncCoordinator(store: reopened, transport: cloud).run(force: true)
        XCTAssertTrue(try reopened.snapshot().pendingEventIDs.isEmpty)
        let count = await cloud.records.count
        XCTAssertEqual(count, 1)
    }

    func testIncomingPageAndTokenRollbackTogetherOnConflict() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: false)
        let originalToken = Data("old".utf8)
        try store.transaction { $0.cloudToken = originalToken }
        var conflict = occurrence(); conflict.url = "https://example.org/different"
        await cloud.configure(records: [occurrence("new"), conflict])
        _ = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(try store.snapshot().events, [occurrence()])
        XCTAssertEqual(try store.snapshot().cloudToken, originalToken)
    }

    func testExpiredTokenFullReplayAndFreshInstallRecovery() async throws {
        let store = try store(), cloud = FixtureCloud()
        let events = [occurrence(), occurrence("resend", date: 5)]
        try store.transaction { $0.cloudToken = Data("expired".utf8) }
        await cloud.configure(records: events, expireOnce: true)
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(status.phase, "synced")
        XCTAssertEqual(Set(try store.snapshot().events.map(\.id)), Set(events.map(\.id)))
        XCTAssertEqual(try store.snapshot().cloudToken, Data("token".utf8))
        let fresh = try self.store()
        _ = await SyncCoordinator(store: fresh, transport: cloud).run()
        XCTAssertEqual(LibraryProjection.items(events: try fresh.snapshot().events), LibraryProjection.items(events: events))
    }

    func testRecreatedZoneRequeuesPreviouslyAcknowledgedHistory() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: false)
        await cloud.configure(recreateOnce: true)
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(status.phase, "synced")
        let uploaded = await cloud.records
        XCTAssertEqual(uploaded, [occurrence()])
    }

    func testZoneRecreatedByAnotherDeviceRestoresAcknowledgedLocalHistory() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: false)
        try store.transaction { $0.cloudToken = Data("deleted-zone-token".utf8) }
        // prepare succeeds because another device (or an interrupted prior run)
        // already recreated the zone; only the old token reveals its reset.
        await cloud.configure(expireOnce: true)
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(status.phase, "synced")
        let uploaded = await cloud.records
        XCTAssertEqual(uploaded, [occurrence()])
    }

    func testNilTokenWithAcknowledgedLocalHistoryRestoresRemote() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: false)
        XCTAssertNil(try store.snapshot().cloudToken)
        _ = await SyncCoordinator(store: store, transport: cloud).run()
        let uploaded = await cloud.records
        XCTAssertEqual(uploaded, [occurrence()])
    }

    func testAccountChangeDuringFetchDoesNotCommitPageOrSendOutbox() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: true)
        await cloud.configure(records: [occurrence("foreign")], changeAfterFetch: true)
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(status.phase, "paused")
        XCTAssertNil(try store.snapshot().cloudToken)
        XCTAssertEqual(try store.snapshot().events, [occurrence()])
        XCTAssertEqual(try store.snapshot().pendingEventIDs, ["first"])
        let calls = await cloud.uploadCalls
        XCTAssertEqual(calls, 0)
    }

    func testAccountChangeDuringUploadCannotAcknowledgePreviousAccount() async throws {
        let store = try store(), cloud = FixtureCloud()
        try store.merge([occurrence()], enqueue: true)
        await cloud.configure(changeAfterUpload: true)
        let status = await SyncCoordinator(store: store, transport: cloud).run()
        XCTAssertEqual(status.phase, "paused")
        XCTAssertEqual(try store.snapshot().pendingEventIDs, ["first"])
    }

    func testWrongAccountAndSignOutNeverSubmit() async throws {
        for account: CloudAccountState in [.available("B"), .signedOut, .unavailable] {
            let store = try store(), cloud = FixtureCloud()
            try store.merge([occurrence()], enqueue: true)
            await cloud.setAccount(account)
            _ = await SyncCoordinator(store: store, transport: cloud).run()
            let calls = await cloud.uploadCalls
            XCTAssertEqual(calls, 0)
            XCTAssertEqual(try store.snapshot().pendingEventIDs, ["first"])
        }
    }

    func testSelectorOfflineSignOutRelaunchAndNewAccountIsolation() async throws {
        let directory = try directory(), cloud = FixtureCloud()
        let selector = AccountStoreSelector(directory: directory)
        let first = try await selector.select(using: cloud)
        try XCTUnwrap(first.store).merge([occurrence()], enqueue: true)
        await cloud.setAccount(.unavailable)
        let offline = try await AccountStoreSelector(directory: directory).select(using: cloud)
        XCTAssertEqual(offline.accountID, "A")
        XCTAssertTrue(offline.canMutate); XCTAssertFalse(offline.canSync)
        await cloud.setAccount(.signedOut)
        let signedOut = try await selector.select(using: cloud)
        XCTAssertFalse(signedOut.canMutate)
        XCTAssertEqual(try signedOut.store?.snapshot().events.count, 1)
        await cloud.setAccount(.unavailable)
        let stillLocked = try await AccountStoreSelector(directory: directory).select(using: cloud)
        XCTAssertFalse(stillLocked.canMutate)
        await cloud.setAccount(.available("B"))
        let second = try await selector.select(using: cloud)
        XCTAssertEqual(second.accountID, "B")
        XCTAssertEqual(try second.store?.snapshot().events.count, 0)
        XCTAssertTrue(second.canMutate)
        await cloud.setAccount(.available("A"))
        let restored = try await selector.select(using: cloud)
        XCTAssertEqual(try restored.store?.snapshot().pendingEventIDs, ["first"])
    }

    func testConcurrentStaleAccountSelectionCannotReplaceNewAccount() async throws {
        let directory = try directory(), cloud = SuspendedAccountCloud()
        let selector = AccountStoreSelector(directory: directory)
        let oldSelection = Task { try await selector.select(using: cloud) }
        while !(await cloud.isSuspended) { await Task.yield() }
        let newSelection = try await selector.select(using: cloud)
        XCTAssertEqual(newSelection.accountID, "B")
        await cloud.releaseOldAccount()
        do {
            _ = try await oldSelection.value
            XCTFail("The stale selection must fail closed")
        } catch { XCTAssertEqual(error as? CloudSyncError, .accountChanged) }
        let offlineCloud = FixtureCloud()
        await offlineCloud.setAccount(.unavailable)
        let persisted = try await AccountStoreSelector(directory: directory).select(using: offlineCloud)
        XCTAssertEqual(persisted.accountID, "B")
    }

    func testDelayedDecisionAndResendConvergeAcrossPagePermutations() async throws {
        let first = occurrence(), resend = occurrence("resend", date: 3)
        let read = ReadingEvent(id: "read", url: first.url, kind: .decision, occurrenceID: first.id,
                                occurredAt: Date(timeIntervalSince1970: 2), clock: 1, deviceID: "phone", state: .read)
        for events in [[first, read, resend], [resend, read, first], [read, first, resend]] {
            let store = try store(), cloud = FixtureCloud()
            let pages = events.enumerated().map { index, event in
                CloudPage(events: [event], token: Data("\(index)".utf8), moreComing: index < 2)
            }
            await cloud.configure(pages: pages)
            _ = await SyncCoordinator(store: store, transport: cloud).run()
            let item = try XCTUnwrap(LibraryProjection.items(events: store.snapshot().events).first)
            XCTAssertEqual(item.state, .unread)
            XCTAssertEqual(item.occurrenceID, resend.id)
        }
    }
}

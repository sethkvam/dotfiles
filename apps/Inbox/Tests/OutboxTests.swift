import Foundation
import Testing
@testable import InboxCore

@MainActor struct OutboxTests {
    private func location() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("state.json")
    }
    private func item(revision: Int = 1) -> InboxItem {
        InboxItem(id: "00000000-0000-4000-8000-000000000001", title: "Fixture", notes: "", workflow: "inbox", labels: [], urls: [], state: "active", revision: revision, updated_at: "2026-09-07")
    }
    private func capture() -> PendingAction {
        PendingAction(changes: ItemChanges(title: "Fixture", notes: "", workflow: "inbox", labels: [], urls: []))
    }
    @Test func queuedCaptureSurvivesRestartWithIdenticalRequest() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let action = capture()
        try Outbox(file: file).enqueue(action)
        let restored = try Outbox(file: file)
        #expect(restored.state.pending == [action])
        #expect(try restored.state.pending[0].body() == action.body())
        #expect(restored.state.receipts.isEmpty)
    }
    @Test func duplicateDeliveryAndLostReceiptDoNotQueueTwice() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let action = capture()
        let phone = try Outbox(file: file)
        try phone.enqueue(action); try phone.enqueue(action)
        #expect(phone.state.pending.count == 1)
        try phone.confirm(action, item: item())
        let restarted = try Outbox(file: file)
        try restarted.enqueue(action)
        #expect(restarted.state.pending.isEmpty)
        #expect(restarted.state.receipts[action.id.uuidString]?.id == item().id)
        let conflicting = PendingAction(id: action.id, changes: ItemChanges(title: "Different", workflow: "inbox"))
        #expect(throws: DeliveryError.conflictingRequest) { try restarted.enqueue(conflicting) }
    }
    @Test func editReplaysKeepOriginalRevisionAndPayload() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let box = try Outbox(file: file)
        let edit = PendingAction(itemID: item().id, revision: 7, changes: ItemChanges(state: "done"))
        try box.enqueue(edit)
        let decoded = try #require(JSONSerialization.jsonObject(with: Outbox(file: file).state.pending[0].body()) as? [String: Any])
        #expect(decoded["revision"] as? Int == 7)
        #expect(decoded["request_id"] as? String == edit.id.uuidString.lowercased())
        #expect((decoded["changes"] as? [String: String])?["state"] == "done")
        #expect(throws: DeliveryError.busyItem) {
            try box.enqueue(PendingAction(itemID: item().id, revision: 7, changes: ItemChanges(state: "archived")))
        }
    }
    @Test func delayedReceiptDoesNotReplaceNewerCachedItem() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let box = try Outbox(file: file); let action = capture()
        try box.enqueue(action); try box.update { $0.items = [item(revision: 3)] }
        try box.confirm(action, item: item(revision: 1))
        #expect(box.state.items[0].revision == 3)
        #expect(box.state.pending.isEmpty)
    }
    @Test func corruptStorageFailsClosedWithoutReplacingBytes() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let bytes = Data("broken but valuable queue".utf8)
        try bytes.write(to: file)
        #expect(throws: (any Error).self) { try Outbox(file: file) }
        #expect(try Data(contentsOf: file) == bytes)
    }
    @Test func failedPersistenceNeverAcknowledgesOrEnqueues() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let blocked = file.appendingPathComponent("child.json")
        let box = try Outbox(file: blocked)
        try Data("parent is a file".utf8).write(to: file)
        #expect(throws: (any Error).self) { try box.enqueue(capture()) }
        #expect(box.state.pending.isEmpty)
        #expect(box.state.receipts.isEmpty)
    }
    @Test func rejectionSurvivesRestartAndWatchReplayAfterDiscard() throws {
        let file = try location(); defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let box = try Outbox(file: file); let action = capture()
        try box.enqueue(action); try box.reject(action, problem: "Conflict")
        #expect(box.state.pending[0].problem == "Conflict")
        try box.update { $0.pending = [] }
        let restarted = try Outbox(file: file)
        try restarted.enqueue(action)
        #expect(restarted.state.pending.isEmpty)
        #expect(restarted.state.rejections[action.id.uuidString] == "Conflict")
    }
    @Test func watchKeepsActionUntilHostReceiptEvenAfterPhoneAccepts() throws {
        let watchFile = try location(), phoneFile = try location()
        defer {
            try? FileManager.default.removeItem(at: watchFile.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: phoneFile.deletingLastPathComponent())
        }
        let watch = try Outbox(file: watchFile), phone = try Outbox(file: phoneFile), action = capture()
        try watch.enqueue(action); try phone.enqueue(action)
        #expect(watch.state.pending.count == 1)
        try phone.confirm(action, item: item())
        #expect(watch.state.pending.count == 1)
        let receipt = try #require(Outbox(file: phoneFile).state.receipts[action.id.uuidString])
        try watch.confirm(action, item: receipt)
        #expect(try Outbox(file: watchFile).state.pending.isEmpty)
    }
    @Test(arguments: ["http://mac.test", "https://mac.test/path", "https://user@mac.test", "https://mac.test?x=1", "https://mac.test#x", "https://mac.test:0", "https://mac.test:65536"])
    func originRejectsUnsafeOrAmbiguousAddresses(_ origin: String) {
        #expect(throws: DeliveryError.invalidOrigin) { try InboxClient(origin: origin) }
    }
    @Test func validationHonorsContractLimits() throws {
        try ItemChanges(title: "😀", workflow: "explore").validate(capture: true)
        #expect(throws: DeliveryError.invalidDraft) { try ItemChanges(title: " ", workflow: "inbox").validate(capture: true) }
        #expect(throws: DeliveryError.invalidDraft) { try ItemChanges(title: String(repeating: "x", count: 241), workflow: "inbox").validate(capture: true) }
        #expect(throws: DeliveryError.invalidDraft) { try ItemChanges(urls: ["file:///private/data"]).validate(capture: false) }
    }
}

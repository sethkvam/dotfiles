import Foundation
import Observation

/// Client-local navigation over canonical items. Only persisted Mac receipts
/// complete a mutation; queued/uncertain actions keep their original identity.
@MainActor @Observable public final class ReviewSession: Identifiable {
    public enum Outcome: String, CaseIterable, Sendable { case explore, implement, archive }
    public enum Result: Equatable, Sendable { case saved, skipped }
    public struct Undo: Equatable, Sendable {
        public let id: UUID
        public let itemID: String
        public let title: String
        public let revision: Int
        public let changes: ItemChanges
        public let previousResult: Result?
        public var blocked = false
    }
    private struct Mutation {
        let action: PendingAction
        let before: ItemChanges
        let previousResult: Result?
        let navigation: Int
        let sequence: Int
        let undoID: UUID?
    }

    public let ids: [String]
    public let needsRefresh: Bool
    public private(set) var items: [String: InboxItem]
    public private(set) var position = 0
    public private(set) var results: [String: Result] = [:]
    public private(set) var undo: Undo?
    public private(set) var reloadRequired: Set<String> = []
    public private(set) var message = ""
    public private(set) var hasError = false
    private var navigation = 0
    private var sequence = 0
    private var mutations: [UUID: Mutation] = [:]

    public init(items: [InboxItem]) {
        let eligible = items.filter { $0.state == "active" && $0.workflow == "inbox" }
        needsRefresh = eligible.contains { $0.captured_at == nil }
        var unique: [String: InboxItem] = [:]
        for item in eligible {
            if (unique[item.id]?.revision ?? 0) <= item.revision { unique[item.id] = item }
        }
        let chosen = unique.values.sorted {
            let left = $0.captured_at ?? "", right = $1.captured_at ?? ""
            return left == right ? $0.id < $1.id : left < right
        }.prefix(10)
        ids = chosen.map(\.id)
        self.items = Dictionary(uniqueKeysWithValues: chosen.map { ($0.id, $0) })
    }

    public var current: InboxItem? { position < ids.count ? items[ids[position]] : nil }
    public var complete: Bool { results.count == ids.count }
    public var savedCount: Int { results.values.filter { $0 == .saved }.count }
    public var skippedCount: Int { results.values.filter { $0 == .skipped }.count }
    public var hasPending: Bool { !mutations.isEmpty }
    public func isPending(_ id: String) -> Bool { mutations.values.contains { $0.action.itemID == id } }

    public func move(_ delta: Int) {
        navigation += 1
        position = max(0, min(ids.count - 1, position + delta))
    }
    public func remaining() {
        if let index = ids.firstIndex(where: { results[$0] == nil }) { navigation += 1; position = index }
    }
    public func skip(_ id: String) {
        guard current?.id == id, !isPending(id) else { return }
        if results[id] == nil { results[id] = .skipped }
        message = "Skipped. The saved item is unchanged."; hasError = false
        position += 1
    }

    public func begin(_ id: String, outcome: Outcome) -> PendingAction? {
        guard !needsRefresh, let item = items[id], item.state == "active",
              !isPending(id), !reloadRequired.contains(id) else { return nil }
        let changes = outcome == .archive ? ItemChanges(state: "archived") : ItemChanges(workflow: outcome.rawValue)
        if changes.workflow == item.workflow || changes.state == item.state { return nil }
        let before = outcome == .archive ? ItemChanges(state: item.state) : ItemChanges(workflow: item.workflow)
        let action = PendingAction(itemID: id, revision: item.revision, changes: changes)
        sequence += 1
        mutations[action.id] = Mutation(action: action, before: before, previousResult: results[id],
                                        navigation: navigation, sequence: sequence, undoID: nil)
        message = "Waiting for Mac confirmation"; hasError = false
        return action
    }

    public func beginUndo() -> PendingAction? {
        guard let undo, !undo.blocked, !isPending(undo.itemID) else { return nil }
        let action = PendingAction(itemID: undo.itemID, revision: undo.revision, changes: undo.changes)
        sequence += 1
        mutations[action.id] = Mutation(action: action, before: undo.changes, previousResult: undo.previousResult,
                                        navigation: navigation, sequence: sequence, undoID: undo.id)
        message = "Waiting for Mac confirmation"; hasError = false
        return action
    }

    /// Enqueue failed before transmission. No outcome or Undo is committed.
    public func submissionFailed(_ id: UUID, message: String) {
        mutations.removeValue(forKey: id)
        self.message = message; hasError = true
    }

    public func reconcile(_ state: LocalState) {
        for mutation in mutations.values.sorted(by: { $0.sequence < $1.sequence }) {
            let action = mutation.action
            if let receipt = state.receipts[action.id.uuidString] {
                guard receipt.id == action.itemID, receipt.revision > (action.revision ?? 0) else {
                    message = "The save receipt does not match. Keep the queued action for recovery."
                    hasError = true
                    continue
                }
                replace(receipt)
                mutations.removeValue(forKey: action.id)
                hasError = false
                if let undoID = mutation.undoID {
                    results[receipt.id] = mutation.previousResult
                    if undo?.id == undoID { undo = nil }
                    message = "Previous classification restored. Your place is unchanged."
                } else {
                    results[receipt.id] = .saved
                    undo = Undo(id: action.id, itemID: receipt.id, title: receipt.title, revision: receipt.revision,
                                changes: mutation.before, previousResult: mutation.previousResult)
                    message = "Saved to inbox"
                    if current?.id == receipt.id && navigation == mutation.navigation { position += 1 }
                }
            } else if let problem = state.rejections[action.id.uuidString] {
                mutations.removeValue(forKey: action.id)
                if let id = action.itemID { reloadRequired.insert(id) }
                if let undoID = mutation.undoID, undo?.id == undoID { undo?.blocked = true }
                message = problem; hasError = true
            }
        }
    }

    /// Explicit reload updates content/revisions, never the session's membership.
    public func reload(_ latest: [InboxItem]) {
        for item in latest where !isPending(item.id) {
            replace(item)
            reloadRequired.remove(item.id)
        }
    }
    private func replace(_ item: InboxItem) {
        if let current = items[item.id], current.revision <= item.revision { items[item.id] = item }
    }
}

import Foundation
import Darwin

/// One owner per process. A failed disk write never advances the in-memory state.
@MainActor public final class Outbox {
    public private(set) var state: LocalState
    private let file: URL
    public init(file: URL) throws {
        self.file = file
        if FileManager.default.fileExists(atPath: file.path) {
            state = try JSONDecoder().decode(LocalState.self, from: Data(contentsOf: file))
        } else { state = LocalState() }
    }
    public func update(_ change: (inout LocalState) throws -> Void) throws {
        var next = state
        try change(&next)
        let parent = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var privateFolder = parent
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try privateFolder.setResourceValues(values)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        let staging = parent.appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staging) }
        try JSONEncoder().encode(next).write(to: staging, options: options)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)
        guard rename(staging.path, file.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        state = next
    }
    public func enqueue(_ action: PendingAction) throws {
        try action.changes.validate(capture: action.itemID == nil)
        guard action.itemID == nil || (UUID(uuidString: action.itemID!) != nil && (action.revision ?? 0) > 0) else { throw DeliveryError.invalidDraft }
        if let existing = state.completedRequests[action.id.uuidString] {
            guard existing.itemID == action.itemID, existing.revision == action.revision, existing.changes == action.changes else { throw DeliveryError.conflictingRequest }
            return
        }
        if state.rejections[action.id.uuidString] != nil { return }
        if let existing = state.pending.first(where: { $0.id == action.id }) {
            guard existing.itemID == action.itemID, existing.revision == action.revision, existing.changes == action.changes else { throw DeliveryError.conflictingRequest }
            return
        }
        if let id = action.itemID, state.pending.contains(where: { $0.itemID == id }) { throw DeliveryError.busyItem }
        try update { $0.pending.append(action) }
    }
    public func confirm(_ action: PendingAction, item: InboxItem, updateCache: Bool = true) throws {
        guard UUID(uuidString: item.id) != nil, item.revision > 0,
              action.itemID == nil || action.itemID == item.id else { throw DeliveryError.invalidReceipt }
        try update {
            $0.receipts[action.id.uuidString] = item
            $0.completedRequests[action.id.uuidString] = action
            $0.pending.removeAll { $0.id == action.id }
            // Relay acknowledgments can replay an old frozen response. The watch
            // list is owned by authoritative phone snapshots, not receipt age.
            guard updateCache else { return }
            if let index = $0.items.firstIndex(where: { $0.id == item.id }) {
                if $0.items[index].revision <= item.revision { $0.items[index] = item }
            } else { $0.items.insert(item, at: 0) }
        }
    }

    public func reject(_ action: PendingAction, problem: String) throws {
        try update {
            $0.rejections[action.id.uuidString] = problem
            if let index = $0.pending.firstIndex(where: { $0.id == action.id }) { $0.pending[index].problem = problem }
        }
    }
}

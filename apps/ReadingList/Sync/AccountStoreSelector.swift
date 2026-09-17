import Foundation

public struct AccountSelection {
    public let store: LibraryStore?
    public let accountID: String?
    public let canSync: Bool
    public let canMutate: Bool
    public let status: String
}

/// This is local selection metadata, never a cloud record. Explicit sign-out locks
/// the old cache; a transient connection failure can reopen the last confirmed cache.
public actor AccountStoreSelector {
    private struct Selection: Codable { var accountID: String?; var locked: Bool = false }
    private let directory: URL
    private var cachedStore: LibraryStore?
    private var selectionGeneration: UInt64 = 0
    public init(directory: URL) { self.directory = directory }

    public func select(using transport: any CloudTransport) async throws -> AccountSelection {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let selectionURL = directory.appendingPathComponent("cloud-account.json")
        let previous: Selection
        if FileManager.default.fileExists(atPath: selectionURL.path) {
            previous = try JSONDecoder().decode(Selection.self, from: Data(contentsOf: selectionURL))
        } else { previous = Selection(accountID: nil) }
        let state: CloudAccountState
        do { state = try await transport.accountState() }
        catch CloudSyncError.accountChanged { state = .signedOut }
        catch { state = .unavailable }
        guard selectionGeneration == generation else { throw CloudSyncError.accountChanged }
        let identity: String?
        let canSync: Bool
        switch state {
        case .available(let id):
            guard id != "demo", !id.isEmpty else { throw CloudSyncError.accountChanged }
            identity = id; canSync = true
        case .signedOut: identity = previous.accountID; canSync = false
        case .unavailable: identity = previous.accountID; canSync = false
        }
        let locked = state == .signedOut || (state == .unavailable && previous.locked)
        if state != .unavailable {
            try JSONEncoder().encode(Selection(accountID: identity, locked: locked)).write(to: selectionURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: selectionURL.path)
        }
        guard let identity else {
            cachedStore = nil
            return AccountSelection(store: nil, accountID: nil, canSync: false, canMutate: false, status: "Sign in to iCloud to open your library")
        }
        if try cachedStore?.snapshot().accountID != identity {
            cachedStore = try LibraryStore(url: directory.appendingPathComponent("account-\(OpaqueIdentity.hash(identity)).sqlite3"), accountID: identity)
        }
        return AccountSelection(store: cachedStore, accountID: identity, canSync: canSync, canMutate: !locked,
                                status: canSync ? "iCloud available" : (locked ? "iCloud signed out; saved library is read-only" : "Offline; using this account’s saved library"))
    }
}

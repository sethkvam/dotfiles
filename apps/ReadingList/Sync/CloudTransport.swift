import Foundation

public enum CloudAccountState: Equatable, Sendable {
    case available(String)
    case signedOut
    case unavailable
}

public enum CloudSyncError: Error, Equatable, Sendable {
    case accountChanged
    case unavailable
    case tokenExpired
    case zoneMissing
    case invalidRecord
    case conflictingEvent
    case transient(retryAfter: TimeInterval?)
}

public struct CloudUploadResult: Sendable {
    public var acknowledged: Set<String>
    public var retryAfter: TimeInterval?
    public var failure: CloudSyncError?
    public init(acknowledged: Set<String>, retryAfter: TimeInterval? = nil, failure: CloudSyncError? = nil) {
        self.acknowledged = acknowledged
        self.retryAfter = retryAfter
        self.failure = failure
    }
}

public struct CloudPage: Sendable {
    public var events: [ReadingEvent]
    public var token: Data
    public var moreComing: Bool
    public init(events: [ReadingEvent], token: Data, moreComing: Bool = false) {
        self.events = events; self.token = token; self.moreComing = moreComing
    }
}

/// Implementations must check the expected identity before AND after each round trip.
/// The coordinator also checks it before committing acknowledgements or fetched pages.
public protocol CloudTransport: Sendable {
    func accountState() async throws -> CloudAccountState
    func prepare(accountID: String) async throws
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage
}

public struct SyncStatus: Codable, Equatable, Sendable {
    public var phase: String
    public var detail: String
    public var attempt: Int
    public var retryAt: Date?
    public var lastSuccess: Date?
    public init(phase: String = "idle", detail: String = "Ready to sync", attempt: Int = 0,
                retryAt: Date? = nil, lastSuccess: Date? = nil) {
        self.phase = phase; self.detail = detail; self.attempt = attempt
        self.retryAt = retryAt; self.lastSuccess = lastSuccess
    }
    public static func read(from store: LibraryStore) throws -> SyncStatus {
        guard let value = try store.snapshot().local["sync.status"], let data = value.data(using: .utf8) else { return .init() }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

/// Own one coordinator per account store. Reentrant calls cannot start concurrent runs.
public actor SyncCoordinator {
    private let store: LibraryStore
    private let transport: any CloudTransport
    private var running = false
    public init(store: LibraryStore, transport: any CloudTransport) { self.store = store; self.transport = transport }

    @discardableResult public func run(force: Bool = false, now: Date = Date()) async -> SyncStatus {
        if running { return (try? SyncStatus.read(from: store)) ?? .init(phase: "syncing", detail: "Sync in progress") }
        running = true
        defer { running = false }
        var status = (try? SyncStatus.read(from: store)) ?? .init()
        if !force, let retryAt = status.retryAt, retryAt > now { return status }
        do {
            let accountID = try store.snapshot().accountID
            guard accountID != "demo" else { throw CloudSyncError.accountChanged }
            try await verify(accountID)
            do { try await transport.prepare(accountID: accountID) }
            catch CloudSyncError.zoneMissing {
                try await verify(accountID)
                try store.transaction { snapshot in
                    snapshot.cloudToken = nil
                    snapshot.pendingEventIDs.formUnion(snapshot.events.map(\.id))
                }
                try await transport.prepare(accountID: accountID)
            }
            try await verify(accountID)
            // Fetch before upload: recover known remote copies and detect divergent IDs.
            var resetToken = false
            var pages = 0
            while true {
                let token = try store.snapshot().cloudToken
                if token == nil {
                    // A full replay can follow another device's zone recreation
                    // or a crash after remote creation but before local requeue.
                    // Re-uploading immutable records also repairs acknowledged
                    // local history missing from the recreated remote zone.
                    try store.transaction { $0.pendingEventIDs.formUnion($0.events.map(\.id)) }
                }
                let page: CloudPage
                do {
                    try await verify(accountID)
                    page = try await transport.fetchChanges(token: token, accountID: accountID)
                } catch CloudSyncError.tokenExpired where !resetToken {
                    try await verify(accountID)
                    try store.transaction { $0.cloudToken = nil }
                    resetToken = true
                    continue
                } catch CloudSyncError.zoneMissing where !resetToken {
                    try await verify(accountID)
                    try store.transaction { snapshot in
                        snapshot.cloudToken = nil
                        snapshot.pendingEventIDs.formUnion(snapshot.events.map(\.id))
                    }
                    try await transport.prepare(accountID: accountID)
                    resetToken = true
                    continue
                }
                try await verify(accountID)
                try store.transaction { snapshot in
                    for event in page.events { try snapshot.insert(event, enqueue: false) }
                    snapshot.cloudToken = page.token
                }
                pages += 1
                if !page.moreComing { break }
                // Bound work per wake. Persisted token resumes at the next page.
                if pages >= 100 { throw CloudSyncError.transient(retryAfter: 1) }
            }
            while true {
                let snapshot = try store.snapshot()
                let pending = Array(snapshot.events.filter { snapshot.pendingEventIDs.contains($0.id) }.sorted { $0.id < $1.id }.prefix(200))
                if pending.isEmpty { break }
                try await verify(accountID)
                let result = try await transport.upload(events: pending, accountID: accountID)
                try await verify(accountID)
                let submitted = Set(pending.map(\.id))
                try store.transaction { $0.pendingEventIDs.subtract(result.acknowledged.intersection(submitted)) }
                if let failure = result.failure { throw failure }
                if !submitted.isSubset(of: result.acknowledged) {
                    throw CloudSyncError.transient(retryAfter: result.retryAfter)
                }
            }
            status = .init(phase: "synced", detail: "Synced with private iCloud", lastSuccess: now)
        } catch {
            let attempt = min(status.attempt + 1, 20)
            var delay = min(3600, 5 * pow(2, Double(min(attempt - 1, 10))))
            if case CloudSyncError.transient(let retryAfter) = error, let retryAfter { delay = max(delay, retryAfter) }
            let paused = (error as? CloudSyncError) == .accountChanged
            let invalid = (error as? CloudSyncError) == .conflictingEvent || (error as? CloudSyncError) == .invalidRecord
                || (error as? LibraryError).map { if case .conflictingEvent = $0 { return true }; return false } == true
            let needsUpgrade = (error as? LibraryError).map { if case .unsupportedVersion = $0 { return true }; return false } == true
            status = .init(phase: needsUpgrade ? "failed" : (paused ? "paused" : (invalid ? "failed" : "waiting")),
                           detail: needsUpgrade ? "A newer Later version is required; sync paused" : (paused ? "iCloud account changed; sync paused" : (invalid ? "Cloud record conflict; saved library preserved" : "Sync pending; saved locally")), attempt: attempt,
                           retryAt: now.addingTimeInterval(delay), lastSuccess: status.lastSuccess)
        }
        do {
            let encoded = String(decoding: try JSONEncoder().encode(status), as: UTF8.self)
            try store.transaction { $0.local["sync.status"] = encoded }
        } catch {
            status.phase = "failed"; status.detail = "Could not save sync status; pending changes retained"
        }
        return status
    }

    private func verify(_ expected: String) async throws {
        switch try await transport.accountState() {
        case .available(let actual) where actual == expected: return
        case .unavailable: throw CloudSyncError.unavailable
        default: throw CloudSyncError.accountChanged
        }
    }
}

import Foundation

@MainActor public protocol InboxTransport {
    func items() async throws -> [InboxItem]
    func deliver(_ action: PendingAction) async throws -> InboxItem
}

extension InboxClient: InboxTransport {}

/// Serializes reads and durable delivery against the single device outbox.
/// Revisions belong to items, not to request ordering or server incarnations.
@MainActor public final class InboxSynchronizer {
    public enum Event {
        case syncing(Bool), changed, notice(String), confirmed(UUID, InboxItem), rejected(UUID, String), finished
    }
    private let outbox: Outbox
    private let makeClient: @MainActor (String) throws -> any InboxTransport
    private let event: @MainActor (Event) -> Void
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var readGeneration: UInt64 = 0

    public init(outbox: Outbox,
                makeClient: @escaping @MainActor (String) throws -> any InboxTransport = { try InboxClient(origin: $0) },
                event: @escaping @MainActor (Event) -> Void = { _ in }) {
        self.outbox = outbox
        self.makeClient = makeClient
        self.event = event
    }

    /// A relay receipt accepted during an outstanding read takes precedence over
    /// that read. The next completed read may authoritatively replace the cache.
    public func invalidateRead() { readGeneration &+= 1 }

    public func synchronize() async {
        if busy { await withCheckedContinuation { waiters.append($0) } }
        guard !Task.isCancelled else { release(); return }
        busy = true
        event(.syncing(true))
        defer { event(.changed); event(.syncing(false)); release() }
        guard !outbox.state.origin.isEmpty else {
            event(.notice("Set the Mac inbox address in Connection")); return
        }
        do {
            let client = try makeClient(outbox.state.origin)
            // A successful read verifies and locks a newly selected destination
            // before any queued mutation can be sent there.
            try await refresh(client)
            var delivered = false
            while let action = outbox.state.pending.first(where: { $0.problem == nil }) {
                try Task.checkCancellation()
                do {
                    let item = try await client.deliver(action)
                    // Even if cancellation arrived with the response, persist a
                    // known receipt. An uncertain response retains the same UUID.
                    try outbox.confirm(action, item: item)
                    delivered = true
                    event(.changed)
                    event(.confirmed(action.id, item))
                } catch let error as DeliveryError {
                    switch error {
                    case .rejected(400), .rejected(404), .rejected(409):
                        try outbox.reject(action, problem: error.localizedDescription)
                        event(.changed)
                        event(.rejected(action.id, error.localizedDescription))
                    default: throw error
                    }
                }
            }
            // Idempotent replay returns the original receipt. Read current truth
            // after delivery instead of leaving that frozen receipt as the list.
            if delivered { try await refresh(client) }
            event(.notice(outbox.state.pending.isEmpty ? (delivered ? "Saved to inbox" : "Up to date") : "Queued actions need attention"))
            event(.finished)
        } catch {
            if !Task.isCancelled, !(error is CancellationError) {
                event(.notice("Unable to refresh inbox. Queued actions are retained. \(error.localizedDescription)"))
            }
        }
    }

    private func refresh(_ client: any InboxTransport) async throws {
        let generation = readGeneration
        let items = try await client.items()
        try Task.checkCancellation()
        guard generation == readGeneration else { throw CancellationError() }
        try outbox.update { $0.items = items; $0.lastRefresh = Date() }
        event(.changed)
    }

    private func release() {
        if waiters.isEmpty { busy = false }
        else { waiters.removeFirst().resume() }
    }
}

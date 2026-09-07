import Foundation
import Observation

@MainActor @Observable final class InboxModel {
    static let shared = InboxModel()
    private(set) var state = LocalState()
    private(set) var isSyncing = false
    var notice = ""
    var captureRequested = false
    var storageFailure: String?
    var confirmationCount = 0
    @ObservationIgnored private var outbox: Outbox?
    @ObservationIgnored var bridge: WatchBridge?
    private var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--demo") || ProcessInfo.processInfo.arguments.contains("--review-demo")
        #else
        false
        #endif
    }

    init(file: URL? = nil) {
        do {
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            var location = file ?? folder.appendingPathComponent("Inbox/device-state.json")
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--demo") {
                location = folder.appendingPathComponent("Inbox/demo-state.json")
            }
            if ProcessInfo.processInfo.arguments.contains("--review-demo") {
                location = folder.appendingPathComponent("Inbox/review-demo-state.json")
                if ProcessInfo.processInfo.arguments.contains("--reset-review-demo"), FileManager.default.fileExists(atPath: location.path) {
                    try FileManager.default.removeItem(at: location)
                }
            }
            #endif
            let box = try Outbox(file: location)
            outbox = box; state = box.state
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--demo"), state.items.isEmpty {
                try box.update { $0.items = [InboxItem(id: "00000000-0000-4000-8000-000000000001", title: "Plan a quiet weekend", notes: "Synthetic demo item. Choose a walk and bring a book.", workflow: "explore", labels: ["personal"], urls: ["https://example.com"], state: "active", revision: 1, updated_at: "2026-09-07T00:00:00Z")] }
                state = box.state
            }
            if ProcessInfo.processInfo.arguments.contains("--review-demo"), state.items.isEmpty {
                try box.update { next in
                    next.items = (1...12).reversed().map { index in
                        let number = String(format: "%02d", index)
                        return InboxItem(id: "00000000-0000-4000-8000-0000000000\(number)",
                                         title: "Review sample \(number)",
                                         notes: "Synthetic review item. Choose a workflow or skip for later.",
                                         workflow: "inbox", labels: ["demo"],
                                         urls: index == 1 && ProcessInfo.processInfo.arguments.contains("--review-demo-links")
                                            ? ["https://example.com/review-one", "https://example.org/review-two"] : [], state: "active",
                                         revision: 1, updated_at: "2026-09-07T12:00:00Z",
                                         captured_at: "2026-09-07T00:\(number):00Z")
                    }
                }
                state = box.state
            }
            #endif
        } catch { storageFailure = "Device storage could not be opened. Your existing queue has been preserved. Close the app and check device storage." }
    }
    func start() {
        guard bridge == nil, storageFailure == nil, !isDemo else { return }
        bridge = WatchBridge(model: self)
    }
    func enqueue(_ action: PendingAction) throws {
        guard let outbox else { throw DeliveryError.invalidReceipt }
        try outbox.enqueue(action); state = outbox.state
        notice = "Queued on this device"
        Task { await synchronize() }
    }
    func setOrigin(_ value: String) throws {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try InboxClient(origin: clean)
        guard let outbox else { throw DeliveryError.invalidReceipt }
        // Changing destinations while a queue exists can duplicate uncertain captures.
        guard !isSyncing else { throw DeliveryError.connectionBusy }
        guard state.origin == clean || (state.lastRefresh == nil && state.receipts.isEmpty) else { throw DeliveryError.destinationLocked }
        try outbox.update { if $0.origin != clean { $0.items = []; $0.lastRefresh = nil }; $0.origin = clean }
        state = outbox.state
    }
    func retry() async {
        await synchronize()
    }
    func synchronize() async {
        guard !isSyncing, let outbox else { return }
        isSyncing = true
        defer { isSyncing = false; state = outbox.state }
        guard !isDemo else { notice = "Demo · actions stay on this device"; return }
        #if os(watchOS)
        bridge?.sendPending()
        notice = state.pending.isEmpty ? "Requested an update from iPhone" : "Waiting for iPhone and Mac"
        #else
        guard !state.origin.isEmpty else { notice = "Set the Mac inbox address in Connection"; return }
        do {
            let client = try InboxClient(origin: state.origin)
            // Verify the selected origin before attempting any queued mutation. A typo
            // remains editable until this read succeeds and locks the destination.
            let items = try await client.items()
            try outbox.update { $0.items = items; $0.lastRefresh = Date() }
            state = outbox.state
            while let action = outbox.state.pending.first(where: { $0.problem == nil }) {
                do {
                    let item = try await client.deliver(action)
                    try outbox.confirm(action, item: item)
                    confirmationCount += 1; notice = "Saved to inbox"
                    state = outbox.state
                    bridge?.sendReceipt(id: action.id, item: item)
                } catch let error as DeliveryError {
                    switch error {
                    case .rejected(400), .rejected(404), .rejected(409):
                        try outbox.reject(action, problem: error.localizedDescription)
                        bridge?.sendRejection(id: action.id, problem: error.localizedDescription)
                    default: throw error
                    }
                }
            }
            state = outbox.state
            if state.pending.isEmpty && notice != "Saved to inbox" { notice = "Up to date" }
            if !state.pending.isEmpty { notice = "Queued actions need attention" }
            bridge?.sendSnapshot()
        } catch { notice = "Unable to reach inbox. Queued actions are retained. \(error.localizedDescription)" }
        #endif
    }
    func receiveAction(_ action: PendingAction) {
        guard let outbox else { return }
        do {
            try outbox.enqueue(action)
            state = outbox.state
            if let item = state.receipts[action.id.uuidString] { bridge?.sendReceipt(id: action.id, item: item) }
            else if let problem = state.rejections[action.id.uuidString] { bridge?.sendRejection(id: action.id, problem: problem) }
            else { Task { await synchronize() } }
        } catch { notice = error.localizedDescription }
    }
    func receiveReceipt(id: UUID, item: InboxItem) {
        guard let outbox, let action = state.pending.first(where: { $0.id == id }) else { return }
        do {
            try outbox.confirm(action, item: item); state = outbox.state
            notice = "Saved to inbox"; confirmationCount += 1
        } catch { notice = error.localizedDescription }
    }
    func receiveRejection(id: UUID, problem: String) {
        guard let outbox, let action = state.pending.first(where: { $0.id == id }) else { return }
        do { try outbox.reject(action, problem: problem); state = outbox.state }
        catch { notice = error.localizedDescription }
    }
    func receiveSnapshot(_ items: [InboxItem], date: Date?) {
        guard let outbox else { return }
        do {
            try outbox.update { next in
                guard (date ?? .distantPast) >= (next.lastRefresh ?? .distantPast) else { return }
                next.items = items.map { incoming in
                    if let cached = next.items.first(where: { $0.id == incoming.id }), cached.revision > incoming.revision { return cached }
                    return incoming
                }
                next.lastRefresh = date
            }
            state = outbox.state
        } catch { notice = error.localizedDescription }
    }
    func removeRejected(_ id: UUID) throws {
        guard let outbox, let action = state.pending.first(where: { $0.id == id }), action.problem != nil else { return }
        try outbox.update { $0.pending.removeAll { $0.id == id } }
        state = outbox.state
    }
}

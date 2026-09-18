import Foundation
import LinkPresentation

/// Phone owns this actor directly. On Mac only ReadingCollector constructs it.
actor ReadingService {
    private let options: LaunchOptions
    private var store: LibraryStore?
    private var transport: CloudKitTransport?
    private var selector: AccountStoreSelector?
    private var sync: SyncCoordinator?
    private var canMutate = true
    private var accountStatus: String?
    private var working = false
    private var enrichmentRunning = false
    private var lastSyncAttempt = Date.distantPast
    init(options: LaunchOptions) { self.options = options }

    private func prepare() async throws {
        if let container = options.cloudContainer {
            if transport == nil { transport = CloudKitTransport(containerIdentifier: container); selector = AccountStoreSelector(directory: options.root.appendingPathComponent("accounts")) }
            let selection = try await selector!.select(using: transport!)
            let oldID = store?.accountID
            store = selection.store; canMutate = selection.canMutate; accountStatus = selection.status
            if options.cloudFixture, selection.canSync, let store { try DemoLibrary.seedCloudVerification(store) }
            if oldID != store?.accountID || sync == nil {
                sync = store.map { SyncCoordinator(store: $0, transport: transport!) }
            }
        } else if store == nil {
            store = try LibraryStore(url: options.root.appendingPathComponent("library.sqlite3"), accountID: options.demo ? "demo" : "local")
            if options.demo && !options.empty { try DemoLibrary.seed(store!) }
            if options.failure { try store?.transaction { $0.local["collection.status"] = "Collection failed · demo permission error" } }
        }
    }
    func handle(_ request: ServiceRequest) async -> ServiceReply {
        do {
            try await prepare()
            guard let store else { return ServiceReply(syncStatus: accountStatus ?? "Sign in to iCloud", canMutate: false) }
            if request.command != "snapshot" {
                guard canMutate, request.expectedAccountID == store.accountID else { throw LibraryError.wrongAccount }
            }
            var eventID: String?
            var conversations: [ConversationChoice] = []
            switch request.command {
            case "decide":
                guard let url = request.url, let occurrence = request.occurrenceID, let state = request.state else { throw LibraryError.invalidEvent }
                eventID = try store.decide(url: url, occurrenceID: occurrence, state: state, requestID: request.requestID).id
            case "undo":
                guard let id = request.eventID else { throw LibraryError.missingDecision }
                eventID = try store.undo(eventID: id, requestID: request.requestID).id
            case "seed": if options.demo { try DemoLibrary.seed(store) }
            case "failure": if options.demo { try store.transaction { $0.local["collection.status"] = "Collection failed · demo permission error" } }
#if os(macOS)
            case "conversations":
                if options.demo {
                    // Exercise the real picker with enough synthetic rows to require scrolling.
                    conversations = (1...300).map {
                        ConversationChoice(id: "synthetic-\($0)", title: String(format: "Synthetic conversation %03d", $0))
                    } + [ConversationChoice(id: "synthetic-self", title: "Synthetic self-conversation")]
                }
                else { conversations = try SQLiteMessagesSource.conversations(databaseURL: messagesURL).map { ConversationChoice(id: $0.id, title: $0.title) } }
            case "selectConversation":
                guard let id = request.conversationID else { throw LibraryError.invalidEvent }
                // Validate current metadata choices locally before persisting any selection.
                if !options.demo {
                    guard try SQLiteMessagesSource.conversations(databaseURL: messagesURL).contains(where: { $0.id == id }) else { throw LibraryError.invalidEvent }
                }
                try store.transaction { $0.local["selectedConversation"] = id }
                await collect(previousMonth: false)
            case "collect": await collect(previousMonth: false)
            case "import": await collect(previousMonth: true)
#endif
            case "snapshot":
                if Date().timeIntervalSince(lastSyncAttempt) >= 60 { Task { await self.synchronize() } }
            default: break
            }
            if request.command == "decide" || request.command == "undo" { Task { await self.synchronize() } }
            var reply = try makeReply(store)
            reply.eventID = eventID; reply.conversations = conversations
            return reply
        } catch {
            var reply = store.flatMap { try? makeReply($0) } ?? ServiceReply()
            // Source adapters may include OS path diagnostics; expose bounded safe descriptions.
            reply.error = (error as? LibraryError)?.localizedDescription ?? "The operation failed. Saved links are safe. Check collection permissions or retry."
            return reply
        }
    }
#if os(macOS)
    private var messagesURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db") }
    private func collect(previousMonth: Bool) async {
        guard !working, let store, canMutate else { return }
        if options.demo {
            if !options.failure { try? store.transaction { $0.local["collection.status"] = "Synthetic library · collection is off" } }
            return
        }
        guard let id = try? store.snapshot().local["selectedConversation"] else { return }
        working = true; defer { working = false }
        do {
            let source = SQLiteMessagesSource(databaseURL: messagesURL, conversationID: id)
            let pipeline = CollectorPipeline(source: source, store: store)
            let report = try previousMonth ? pipeline.importPreviousMonth() : pipeline.collect()
            try store.transaction {
                $0.local["collection.status"] = report.pendingDecodes == 0 ? "Collected \(Date().formatted(date: .omitted, time: .shortened))" : "Collected · \(report.pendingDecodes) messages awaiting decoding"
                $0.local["collection.lastSuccess"] = String(Date().timeIntervalSince1970)
            }
            Task { await self.enrichTitles() }
        } catch {
            try? store.transaction { $0.local["collection.status"] = "Collection failed · check Messages permission and selected conversation" }
        }
    }
#endif
    private func makeReply(_ store: LibraryStore) throws -> ServiceReply {
        let snapshot = try store.snapshot()
        let cloudStatus = try? SyncStatus.read(from: store)
#if os(macOS)
        let collectionText = snapshot.local["collection.status"] ?? "Collection has not been set up"
#else
        let collectionText = options.demo ? (snapshot.local["collection.status"] ?? "Synthetic library · collection is off") : "Collection runs on your Mac · new links wait while it sleeps"
#endif
        let syncText: String
        if options.demo { syncText = "Demo · saved locally, no iCloud" }
        else if options.cloudContainer == nil { syncText = "Saved locally · iCloud setup required" }
        else if !canMutate { syncText = accountStatus ?? "Account paused" }
        else { syncText = "\(cloudStatus?.detail ?? accountStatus ?? "iCloud waiting") · \(snapshot.pendingEventIDs.count) pending" }
        return ServiceReply(items: LibraryProjection.items(events: snapshot.events),
                            collectionStatus: collectionText,
                            syncStatus: syncText, selectedConversationID: snapshot.local["selectedConversation"],
                            canMutate: canMutate, accountID: snapshot.accountID)
    }
    func tick() async {
        do { try await prepare() } catch { return }
#if os(macOS)
        await collect(previousMonth: false)
#endif
        await synchronize()
    }
    private func synchronize() async {
        lastSyncAttempt = Date()
        if let sync { _ = await sync.run() }
    }
    private func enrichTitles() async {
        guard !enrichmentRunning, !options.demo, let capturedStore = store, canMutate else { return }
        enrichmentRunning = true; defer { enrichmentRunning = false }
        let snapshot = try? capturedStore.snapshot()
        let items = LibraryProjection.items(events: snapshot?.events ?? []).filter {
            $0.title == nil && Date().timeIntervalSince1970 - (Double(snapshot?.local["titleRetry:\(OpaqueIdentity.hash($0.url))"] ?? "0") ?? 0) > 86_400
        }.prefix(5)
        for item in items {
            guard let url = URL(string: item.url) else { continue }
            let provider = LPMetadataProvider(); provider.timeout = 10; provider.shouldFetchSubresources = false
            do {
                let metadata = try await provider.startFetchingMetadata(for: url)
                guard let title = metadata.title, !title.isEmpty else { continue }
                // Metadata belongs to the captured account and never mutates reading decisions.
                try capturedStore.transaction { state in
                    try state.insert(ReadingEvent(id: UUID().uuidString, url: item.url, kind: .metadata,
                        occurrenceID: item.occurrenceID, occurredAt: Date(), clock: state.clock + 1,
                        deviceID: state.deviceID, title: String(title.prefix(4096))), enqueue: true)
                }
            } catch { }
            try? capturedStore.transaction { $0.local["titleRetry:\(OpaqueIdentity.hash(item.url))"] = String(Date().timeIntervalSince1970) }
        }
    }
}

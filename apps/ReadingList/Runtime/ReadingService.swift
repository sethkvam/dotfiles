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
    private var enrichmentRunning = false
    private var lastSyncAttempt = Date.distantPast
    private let sourceDatabaseURL: URL?
    private let enrichMetadata: Bool
    private let contentFetcher: any ContentFetching
    private var contentCache: ContentCache?
    private var contentOwner: String?
    private var contentGeneration = UUID()
    private var contentJobs: [String: Task<Void, Never>] = [:]
    init(options: LaunchOptions, sourceDatabaseURL: URL? = nil, enrichMetadata: Bool = true, contentFetcher: any ContentFetching = DefaultContentFetcher()) {
        self.options = options
        self.sourceDatabaseURL = sourceDatabaseURL
        self.enrichMetadata = enrichMetadata
        self.contentFetcher = contentFetcher
    }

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
            if options.demo && !options.empty { try options.publicReaderDemo ? DemoLibrary.seedPublicExamples(store!) : DemoLibrary.seed(store!) }
            if options.failure { try store?.transaction { $0.local["collection.status"] = "Collection failed · demo permission error" } }
        }
        if let contentOwner, contentOwner != store?.accountID || !canMutate {
            contentJobs.values.forEach { $0.cancel() }; contentJobs.removeAll()
            contentGeneration = UUID(); contentCache = nil; self.contentOwner = nil
        }
    }
    func handle(_ request: ServiceRequest) async -> ServiceReply {
        do {
            try await prepare()
            guard let store else { return ServiceReply(syncStatus: accountStatus ?? "Sign in to iCloud", canMutate: false) }
            if request.command != "snapshot" {
                guard canMutate, request.expectedAccountID == store.accountID else { throw LibraryError.wrongAccount }
            }
            if request.command == "notes" {
                guard let id = request.url else { throw LibraryError.missingOccurrence }
                return ServiceReply(notes: try store.notes(for: id), canMutate: canMutate, accountID: store.accountID)
            }
            if request.command == "content" || request.command == "refreshContent" {
                guard let url = request.url, try store.snapshot().events.contains(where: { $0.kind == .occurrence && $0.url == url }) else { throw LibraryError.missingOccurrence }
                let content = try requestContent(url: url, store: store, refresh: request.command == "refreshContent")
                return ServiceReply(content: content, canMutate: canMutate, accountID: store.accountID)
            }
            var createdItemID: String?
            var eventID: String?
            var conversations: [ConversationChoice] = []
            switch request.command {
            case "createItem":
                createdItemID = try store.createItem(url: request.url, text: request.text, notes: request.notes ?? "", requestID: request.requestID)
            case "saveNotes":
                guard let id = request.url, let notes = request.notes, let expected = request.expectedNotes else { throw LibraryError.invalidEvent }
                try store.saveNotes(notes, for: id, replacing: expected)
            case "setCategory":
                guard let id = request.categoryID, let name = request.categoryName else { throw LibraryError.invalidEvent }
                _ = try store.setCategory(id: id, name: name, color: request.categoryColor, parentID: request.categoryParentID, requestID: request.requestID)
            case "deleteCategory":
                guard let id = request.categoryID else { throw LibraryError.invalidEvent }
                _ = try store.deleteCategory(id: id, requestID: request.requestID)
            case "assignCategory":
                guard let id = request.categoryID, let url = request.url, let assigned = request.assigned else { throw LibraryError.invalidEvent }
                _ = try store.assignCategory(url: url, categoryID: id, assigned: assigned, requestID: request.requestID)
            case "decide":
                guard let url = request.url, let occurrence = request.occurrenceID, let state = request.state else { throw LibraryError.invalidEvent }
                if url.hasPrefix("local-text:") {
                    guard url == occurrence else { throw LibraryError.missingOccurrence }
                    eventID = try store.decideText(id: url, state: state, requestID: request.requestID)
                } else {
                    eventID = try store.decide(url: url, occurrenceID: occurrence, state: state, requestID: request.requestID).id
                }
            case "undo":
                guard let id = request.eventID else { throw LibraryError.missingDecision }
                if try store.snapshot().localTexts?.decisions.contains(where: { $0.id == id }) == true {
                    eventID = try store.undoText(eventID: id, requestID: request.requestID)
                } else { eventID = try store.undo(eventID: id, requestID: request.requestID).id }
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
                try collect(previousMonth: false)
            case "collect": try collect(previousMonth: false)
            case "import": try collect(previousMonth: true)
#endif
            case "snapshot":
                if Date().timeIntervalSince(lastSyncAttempt) >= 60 { Task { await self.synchronize() } }
            default: break
            }
            if ["createItem", "decide", "undo", "setCategory", "deleteCategory", "assignCategory"].contains(request.command) { Task { await self.synchronize() } }
            var reply = try makeReply(store)
            reply.createdItemID = createdItemID
            reply.eventID = eventID; reply.conversations = conversations
            return reply
        } catch {
            var reply = store.flatMap { try? makeReply($0) } ?? ServiceReply()
            // Source adapters may include OS path diagnostics; expose bounded safe descriptions.
            reply.error = Self.safeDescription(error)
            return reply
        }
    }
#if os(macOS)
    private var messagesURL: URL { sourceDatabaseURL ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db") }
    private func collect(previousMonth: Bool) throws {
        guard let store, canMutate else { throw LibraryError.wrongAccount }
        if options.demo {
            if !options.failure { try store.transaction { $0.local["collection.status"] = "Synthetic library · collection is off" } }
            return
        }
        do {
            guard let id = try store.snapshot().local["selectedConversation"] else {
                throw MessagesSourceError.invalidConversation
            }
            let source = SQLiteMessagesSource(databaseURL: messagesURL, conversationID: id)
            let pipeline = CollectorPipeline(source: source, store: store)
            _ = try previousMonth ? pipeline.importPreviousMonth() : pipeline.collect()
            Task { await self.enrichTitles() }
        } catch {
            let detail = Self.safeDescription(error)
            try? store.transaction { $0.local["collection.status"] = "Collection failed · " + detail }
            throw error
        }
    }
#endif
    private static func safeDescription(_ error: Error) -> String {
#if os(macOS)
        if let error = error as? MessagesSourceError { return error.localizedDescription }
#endif
        if let error = error as? LibraryError { return error.localizedDescription }
        return "The operation failed. Saved links are safe. Check collection permissions or retry."
    }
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
        return ServiceReply(categories: CategoryProjection.categories(events: snapshot.events),
                            assignments: CategoryProjection.assignments(events: snapshot.events),
                            items: (LibraryProjection.items(events: snapshot.events) + (snapshot.localTexts?.items ?? [])).sorted(by: LibraryProjection.newestFirst),
                            collectionStatus: collectionText,
                            syncStatus: syncText, selectedConversationID: snapshot.local["selectedConversation"],
                            canMutate: canMutate, accountID: snapshot.accountID)
    }
    private func requestContent(url: String, store: LibraryStore, refresh: Bool) throws -> ContentReply {
        if contentOwner != store.accountID {
            contentJobs.values.forEach { $0.cancel() }; contentJobs.removeAll()
            contentGeneration = UUID()
            contentCache = try ContentCache(url: store.url.appendingPathExtension("content.sqlite3"), accountID: store.accountID)
            contentOwner = store.accountID
        }
        let cache = contentCache!
        var value = try cache.read(url: url)
        let shouldFetch = refresh || (value.snapshot == nil && value.fetch == nil)
        guard shouldFetch, contentJobs[url] == nil else { return value }
        if let retryAt = value.fetch?.retryAt, retryAt > Date() { return value }
        guard contentJobs.count < 2 else {
            value.fetch = ContentFetch(url: url, status: value.snapshot == nil ? .failure : .stale,
                retryAt: Date().addingTimeInterval(2), message: "Two downloads are running. Retry shortly.")
            return value
        }
        let attempts = (value.fetch?.attempts ?? 0) + 1
        value.fetch = ContentFetch(url: url, status: .loading, attempts: attempts)
        try cache.save(value)
        let generation = contentGeneration
        let fetcher = contentFetcher
        let demo = options.demo && !options.publicReaderDemo
        let scenario = options.readerScenario
        contentJobs[url] = Task { [weak self] in
            let result: Result<ContentSnapshot, Error>
            do {
                let snapshot = try await (demo ? Self.demoContent(url: url, scenario: scenario, attempt: attempts) : fetcher.fetch(url: url))
                result = .success(snapshot)
            } catch { result = .failure(error) }
            await self?.finishContent(url: url, generation: generation, cache: cache, result: result)
        }
        return value
    }
    private func finishContent(url: String, generation: UUID, cache: ContentCache, result: Result<ContentSnapshot, Error>) async {
        defer { if generation == contentGeneration { contentJobs[url] = nil } }
        // Recheck identity after network suspension. Failure only updates the captured job's safe status.
        do { try await prepare() }
        catch { if generation == contentGeneration { failContent(url: url, cache: cache, message: "Account verification was interrupted. Retry when connected.") }; return }
        guard generation == contentGeneration, store?.accountID == cache.accountID, canMutate else {
            return // Reopening this account recovers its interrupted rows; never overwrite a newer generation.

        }
        do {
            var value = try cache.read(url: url)
            let attempts = value.fetch?.attempts ?? 1
            switch result {
            case .success(let snapshot):
                guard snapshot.url == url, snapshot.body.utf8.count <= ContentCache.bodyLimit else { throw LibraryError.invalidEvent }
                value.snapshot = snapshot
                value.fetch = ContentFetch(url: url, status: .ready, attempts: attempts)
                try cache.save(value)
            case .failure(let error):
                failContent(url: url, cache: cache,
                    message: (error as? ContentError)?.localizedDescription ?? "The download failed. Retry or open the original website.",
                    unavailable: (error as? ContentError)?.isUnavailable == true)
            }
        } catch { failContent(url: url, cache: cache, message: "This content could not be saved. Retry or open the original website.") }
    }
    private func failContent(url: String, cache: ContentCache, message: String, unavailable: Bool = false) {
        guard var value = try? cache.read(url: url) else { return }
        let attempts = value.fetch?.attempts ?? 1
        value.fetch = ContentFetch(url: url, status: value.snapshot != nil ? .stale : (unavailable ? .unavailable : .failure),
            attempts: attempts, retryAt: Date().addingTimeInterval(min(300, 30 * Double(attempts))), message: message)
        try? cache.save(value)
    }
    private static func demoContent(url: String, scenario: String, attempt: Int) async throws -> ContentSnapshot {
        try await Task.sleep(for: .milliseconds(400))
        if scenario == "unavailable" { throw ContentError.unavailable }
        if scenario == "refreshFailure" && attempt > 1 { throw ContentError.network }
        return ContentSnapshot(url: url, title: "A quieter place to read", byline: "Later demo", body:
            "<h2>A quieter place to read</h2><p>This synthetic article is saved on this device. Opening it leaves your reading decision unchanged.</p><h3>Make room for the useful things</h3>" +
            String(repeating: "<p>Good tools give a small idea room to grow. Read at your own pace, follow a link when you want more context, and return to your library whenever you are ready.</p>", count: 12) +
            "<p><a href=\"https://example.com/context\">More context</a></p>", extractorVersion: "synthetic-1")
    }
    func tick() async {
        do { try await prepare() } catch { return }
#if os(macOS)
        if options.demo || (try? store?.snapshot().local["selectedConversation"]) != nil {
            try? collect(previousMonth: false)
        }
#endif
        await synchronize()
    }
    private func synchronize() async {
        lastSyncAttempt = Date()
        if let sync { _ = await sync.run() }
    }
    private func enrichTitles() async {
        guard enrichMetadata, !enrichmentRunning, !options.demo, let capturedStore = store, canMutate else { return }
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
                    guard state.clock < Int64.max else { throw LibraryError.clockExhausted }
                    try state.insert(ReadingEvent(id: UUID().uuidString, url: item.url, kind: .metadata,
                        occurrenceID: item.occurrenceID, occurredAt: Date(), clock: state.clock + 1,
                        deviceID: state.deviceID, title: String(title.prefix(4096))), enqueue: true)
                }
            } catch { }
            try? capturedStore.transaction { $0.local["titleRetry:\(OpaqueIdentity.hash(item.url))"] = String(Date().timeIntervalSince1970) }
        }
    }
}
